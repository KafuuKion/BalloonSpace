import AppKit
import QuartzCore
import Metal
import BalloonCore

/// 层级管理（P3核心 / P6双层迁移）：每块显示器三张透明穿透表面（后方：桌面层之上；窗口层：浮动层；前方：状态栏之下），
/// 每张表面持有一个`CAMetalLayer`（渲染管线由模块开发agent接入）；按快照里每只气球的`layer`决定它画在哪张表面（归属切换在帧边界完成）。
/// 渲染由`BalloonRenderer`（Metal）负责。CoreGraphics占位绘制已随Metal管线接入归档到`__deprecated/`。
final class LayerManager {
    var r141OffscreenTarget: (MTLTexture, Vector2, Vector2)?
    private(set) var r141LastRenderSucceeded = false
    private var r141PreviewWindow: OverlayWindow?
    private var r141PreviewMetal: CAMetalLayer?
    private var r141PreviewMeter: PresentationCadenceMeter?
    private var r141PreviewCamera: (Vector2, Vector2)?
    private var r141PreviewDisplayID: Int?
    private var r141PreviewIsFixedScreen = false
    private var r141PreviewMarquee: CAShapeLayer?
    private var r141PreviewMarqueeRect: BoardRect?
    private var r141PointerEvents = 0
    private var r141LastPointerEvent: String?
    private var r141ModifierEvents = 0
    private var r141LastModifierFlags: UInt = 0

    func r141ShowPreview(origin: Vector2, size: Vector2, screen selectedScreen: NSScreen? = nil,
                         frame fixedFrame: NSRect? = nil, displayID: Int? = nil) throws {
        guard let screen = selectedScreen ?? NSScreen.main ?? NSScreen.screens.first else { throw IPCError("No screen available for candidate overlay") }
        r141PreviewCamera = (origin, size)
        r141PreviewDisplayID = displayID
        r141PreviewIsFixedScreen = fixedFrame != nil
        let side = min(640.0, screen.visibleFrame.width * 0.8, screen.visibleFrame.height * 0.8)
        let frame = fixedFrame ?? NSRect(x: screen.visibleFrame.midX - side / 2, y: screen.visibleFrame.midY - side / 2, width: side, height: side)
        if let window = r141PreviewWindow, let view = window.contentView, let metal = r141PreviewMetal {
            window.setFrame(frame, display: true)
            view.frame = NSRect(origin: .zero, size: frame.size)
            metal.frame = view.bounds; metal.contentsScale = screen.backingScaleFactor
            metal.drawableSize = CGSize(width: frame.width * screen.backingScaleFactor, height: frame.height * screen.backingScaleFactor)
            r141PreviewMarquee?.frame = view.bounds
            r141SetPreviewMarquee(r141PreviewMarqueeRect)
            window.orderFrontRegardless(); r141UpdatePointerCapture()
            return
        }
        let window = OverlayWindow(contentRect: frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.r141AcceptsKey = true
        window.title = "BalloonSpace R141"
        window.isOpaque = false; window.backgroundColor = .clear; window.hasShadow = false
        window.level = .floating; window.ignoresMouseEvents = true; window.acceptsMouseMovedEvents = true
        let view = InteractiveView(frame: NSRect(origin: .zero, size: frame.size))
        view.manager = self; view.wantsLayer = true; view.layer?.backgroundColor = NSColor.clear.cgColor
        view.setAccessibilityElement(true); view.setAccessibilityLabel("BalloonSpace R141 balloon overlay")
        let metal = Self.makeMetalLayer(device: renderer?.device, bounds: view.bounds, scale: screen.backingScaleFactor, pixelFormat: edrHighlightsEnabled ? .rgba16Float : .bgra8Unorm)
        metal.drawableSize = CGSize(width: frame.width * screen.backingScaleFactor, height: frame.height * screen.backingScaleFactor)
        view.layer?.addSublayer(metal); window.contentView = view
        let marquee = CAShapeLayer()
        marquee.frame = view.bounds; marquee.contentsScale = screen.backingScaleFactor
        marquee.fillColor = NSColor.selectedControlColor.withAlphaComponent(0.10).cgColor
        marquee.strokeColor = NSColor.selectedControlColor.cgColor; marquee.lineWidth = 1
        marquee.isHidden = true; view.layer?.addSublayer(marquee)
        r141PreviewMarquee = marquee
        r141PreviewWindow = window; r141PreviewMetal = metal
        r141PreviewMeter = PresentationCadenceMeter(displayID: 0, layer: "r141-preview", generation: 1)
        window.orderFrontRegardless(); r141UpdatePointerCapture()
    }
    func r141HidePreview() {
        invalidateFuturePressure()
        r141PreviewWindow?.orderOut(nil)
    }
    func r141ToWorld(_ point: NSPoint) -> Vector2 {
        guard let window = r141PreviewWindow, let (origin, size) = r141PreviewCamera else { return .zero }
        return Vector2(x: origin.x + Double((point.x - window.frame.minX) / window.frame.width) * size.x,
                       y: origin.y + Double((point.y - window.frame.minY) / window.frame.height) * size.y)
    }
    func r141UpdatePointerCapture() {
        guard pointerMappingReady,
              pointerWindowSnapshot.isCurrent() || (router?.capturesRegardlessOfHit ?? false) else {
            releaseClickCapture()
            r141PreviewWindow?.ignoresMouseEvents = true
            return
        }
        if nativeDesktopRequested {
            // The owned renderer does not run the legacy display-link input poll.
            // Reuse its normal hit/held-gesture policy, without exposing hidden windows.
            if powerLevel < .frozenHidden && surfaces.contains(where: { $0.window.isVisible }) {
                updateClickThrough(at: NSEvent.mouseLocation)
                for surface in surfaces where !surface.window.isVisible {
                    surface.window.ignoresMouseEvents = true
                }
            } else { releaseClickCapture() }
            return
        }
        guard let window = r141PreviewWindow, window.isVisible else { return }
        window.ignoresMouseEvents = !(router?.shouldCapture(at: NSEvent.mouseLocation) ?? false)
    }
    private func r141RecordPointer(_ kind: String) { r141PointerEvents += 1; r141LastPointerEvent = kind }
    func r141RecordModifierChange(_ flags: NSEvent.ModifierFlags) {
        r141ModifierEvents += 1; r141LastModifierFlags = flags.rawValue
    }
    func r141SetPreviewMarquee(_ rect: BoardRect?) {
        r141PreviewMarqueeRect = rect
        guard let marquee = r141PreviewMarquee, let window = r141PreviewWindow,
              let (origin, size) = r141PreviewCamera, size.x > 0, size.y > 0, let rect else {
            r141PreviewMarquee?.isHidden = true; r141PreviewMarquee?.path = nil
            return
        }
        let bounds = NSRect(x: (rect.minX - origin.x) / size.x * window.frame.width,
                            y: (rect.minY - origin.y) / size.y * window.frame.height,
                            width: rect.width / size.x * window.frame.width,
                            height: rect.height / size.y * window.frame.height)
        marquee.path = CGPath(rect: bounds, transform: nil); marquee.isHidden = false
    }
    func r141PreviewDiagnostics() -> [String: Any] {
        var report: [String: Any] = ["visible": r141PreviewWindow?.isVisible ?? false, "onActiveSpace": r141PreviewWindow?.isOnActiveSpace ?? false,
            "pointerEvents": r141PointerEvents, "lastPointerEvent": r141LastPointerEvent as Any? ?? NSNull(), "windowTitle": "BalloonSpace R141",
            "modifierEvents": r141ModifierEvents, "lastModifierFlags": r141LastModifierFlags,
            "viewMode": r141PreviewIsFixedScreen ? "fixed-screen" : "preview",
            "displayID": r141PreviewDisplayID as Any? ?? NSNull(), "marqueeVisible": !(r141PreviewMarquee?.isHidden ?? true)]
        if let (origin, size) = r141PreviewCamera {
            report["cameraOrigin"] = [origin.x, origin.y]; report["cameraSize"] = [size.x, size.y]
        }
        if let w = r141PreviewWindow { report["windowFramePoints"] = [w.frame.minX, w.frame.minY, w.frame.width, w.frame.height] }
        let sampledHostTime = CACurrentMediaTime(), windowSeconds = 1.0
        if let meter = r141PreviewMeter?.snapshot(now: sampledHostTime, width: windowSeconds) {
            report["submittedDrawables"] = meter.submittedTotal
            report["presentedDrawables"] = meter.validPresentedTotal
            report["presentationCallbacks"] = meter.callbacksTotal
            func windowFields(_ value: CadenceWindowSnapshot) -> [String: Any] {
                ["eventCount": value.eventCount,
                 "ratePerSecond": value.ratePerSecond as Any? ?? NSNull(),
                 "intervalMeanSeconds": value.intervalMeanSeconds as Any? ?? NSNull(),
                 "intervalMaximumSeconds": value.intervalMaximumSeconds as Any? ?? NSNull(),
                 "lastEventAgeSeconds": value.lastEventAgeSeconds as Any? ?? NSNull(),
                 "observedSeconds": value.observedSeconds, "truncated": value.truncated]
            }
            report["presentationCadence"] = [
                "sampledHostTime": sampledHostTime, "requestedWindowSeconds": windowSeconds,
                "submitted": windowFields(meter.submitted), "presented": windowFields(meter.presented)]
        }
        return report
    }
    private(set) var nativeDesktopVisible = false
    /// Presentation intent survives a temporarily empty display set; explicit teardown clears it.
    private(set) var nativeDesktopRequested = false
    private var nativeDesktopSubmittedSurfaces = 0

    /// The release uses the normal product's display/layer surfaces. The owned
    /// geometry is still supplied by the current Runtime and renderer bridge.
    func nativeShowDesktop(displays: DisplayManager) {
        precondition(Thread.isMainThread)
        guard !LiquidReleaseBootstrap.isHeadless else { return }
        nativeDesktopRequested = true
        r141HidePreview()
        r141OffscreenTarget = nil
        rebuild(displays: displays)
        nativeDesktopVisible = !surfaces.isEmpty
    }

    func nativeHideDesktop() {
        precondition(Thread.isMainThread)
        releaseClickCapture()
        teardown()
        r141OffscreenTarget = nil
    }

    func nativeDesktopDiagnostics() -> [String: Any] {
        precondition(Thread.isMainThread)
        return ["visible": nativeDesktopVisible && surfaces.contains { $0.window.isVisible },
            "onActiveSpace": surfaces.contains { $0.window.isOnActiveSpace },
            "viewMode": "desktop-layers", "surfaceCount": surfaces.count,
            "visibleSurfaceCount": surfaces.filter { $0.window.isVisible }.count,
            "displayIDs": Array(Set(surfaces.map { $0.displayID })).sorted(),
            "surfaceKeys": surfaces.map { "\($0.displayID)/\($0.layer.rawValue)" },
            "lastFrameAssignment": lastFrameAssignment,
            "lastCommitOrder": lastCommitOrder,
            "lastSubmittedSurfaceCount": nativeDesktopSubmittedSurfaces,
            "pointerEvents": r141PointerEvents, "modifierEvents": r141ModifierEvents,
            "lastRenderSucceeded": r141LastRenderSucceeded]
    }
    private final class OverlayWindow: NSWindow {
        var r141AcceptsKey = false
        override var canBecomeKey: Bool { r141AcceptsKey }
        override var canBecomeMain: Bool { false }
    }

    /// 覆盖窗口上的交互视图（P4）：只在光标落在气球上时才收到事件（窗口的`ignoresMouseEvents`由`updateClickThrough`开关）。
    final class InteractiveView: NSView {
        weak var manager: LayerManager?
        override init(frame frameRect: NSRect) {
            super.init(frame: frameRect)
            // An interactive surface takes clicks across its whole screen. Follow the pointer so it
            // returns to click-through as soon as the cursor leaves a balloon, not at the next tick.
            addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .activeAlways, .inVisibleRect],
                                           owner: self, userInfo: nil))
        }
        required init?(coder: NSCoder) { fatalError("InteractiveView is created in code only") }
        override func pressureChange(with event: NSEvent) {
            guard let host = manager?.pressureHost(for: self) else {
                super.pressureChange(with: event); return
            }
            host.pressureChange(event)
        }
        override func viewWillMove(toWindow newWindow: NSWindow?) {
            if newWindow !== window, manager?.pressureHost(for: self) != nil {
                manager?.invalidateFuturePressure()
            }
            super.viewWillMove(toWindow: newWindow)
        }
        override var isFlipped: Bool { false }
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        /// Use the delivered event's position even when the cursor has already advanced.
        private func screenPoint(for event: NSEvent) -> NSPoint {
            let point = event.locationInWindow
            return event.window?.convertPoint(toScreen: point) ?? point
        }

        override func mouseMoved(with event: NSEvent) {
            // Our own surface saw a button-free move, so any release of ours was already delivered:
            // a gesture still held here lost its release and must not keep capturing the screen.
            manager?.router?.endHoldAfterLostRelease(pressedButtons: NSEvent.pressedMouseButtons)
            manager?.r141UpdatePointerCapture()
        }
        override func mouseDown(with event: NSEvent) {
            let point = screenPoint(for: event)
            manager?.r141RecordPointer("mouseDown")
            if manager?.r141PreviewWindow === window { window?.makeKey() }
            manager?.retirePressureOutside(self)
            if let host = manager?.pressureHost(for: self), let router = manager?.router {
                host.mouseDown(event, currentGesture: { router.pressureGestureIdentity }) { token in
                    router.mouseDown(at: point, modifiers: event.modifierFlags,
                                     rightButton: false, timestamp: event.timestamp, pressureDispatch: token)
                }
            } else {
                manager?.router?.mouseDown(at: point, modifiers: event.modifierFlags,
                                           rightButton: false, timestamp: event.timestamp)
            }
        }
        override func mouseDragged(with event: NSEvent) {
            let pressureDelivery = manager?.pressureHost(for: self)?.captureAuxiliary(event)
            manager?.r141RecordPointer("mouseDragged")
            manager?.router?.mouseDragged(to: screenPoint(for: event), modifiers: event.modifierFlags,
                                          rightButton: false, timestamp: event.timestamp)
            pressureDelivery?()
        }
        override func mouseUp(with event: NSEvent) {
            let point = screenPoint(for: event)
            defer {
                manager?.r141UpdatePointerCapture()
            }
            let pressureDelivery = manager?.pressureHost(for: self)?.captureAuxiliary(event)
            manager?.r141RecordPointer("mouseUp")
            manager?.router?.mouseUp(at: point, modifiers: event.modifierFlags, rightButton: false)
            pressureDelivery?()
        }
        override func rightMouseDown(with event: NSEvent) {
            let point = screenPoint(for: event)
            manager?.r141RecordPointer("rightMouseDown")
            if manager?.r141PreviewWindow === window { window?.makeKey() }
            manager?.retirePressureOutside(self)
            if let host = manager?.pressureHost(for: self), let router = manager?.router {
                host.mouseDown(event, currentGesture: { router.pressureGestureIdentity }) { token in
                    router.mouseDown(at: point, modifiers: event.modifierFlags,
                                     rightButton: true, timestamp: event.timestamp, pressureDispatch: token)
                }
            } else {
                manager?.router?.mouseDown(at: point, modifiers: event.modifierFlags,
                                           rightButton: true, timestamp: event.timestamp)
            }
        }
        override func rightMouseDragged(with event: NSEvent) {
            manager?.r141RecordPointer("rightMouseDragged")
            manager?.router?.mouseDragged(to: screenPoint(for: event), modifiers: event.modifierFlags, rightButton: true)
        }
        override func rightMouseUp(with event: NSEvent) {
            let point = screenPoint(for: event)
            defer {
                manager?.r141UpdatePointerCapture()
            }
            manager?.r141RecordPointer("rightMouseUp")
            manager?.router?.mouseUp(at: point, modifiers: event.modifierFlags, rightButton: true)
        }
    }

    private struct Surface: SurfaceProbeLike {
        var window: OverlayWindow
        var metalLayer: CAMetalLayer
        var marquee: CAShapeLayer
        var screenFrame: NSRect
        var displayID: Int
        var layer: BalloonLayer
        var presentationMetrics: PresentationCadenceMeter?
        /// 上一帧画过东西（空了要再清一次，之后就不必每帧提交）。
        var hadContent = false

        var probeLayer: BalloonLayer { layer }
        var probeScreenFrame: NSRect { screenFrame }
    }

    private var surfaces: [Surface] = []
    private var diagnosticGeneration: UInt64 = 0

    // Main-thread reader, independent buckets; never sum surface rates.
    func presentationCadenceDiagnostics(now: Double = CACurrentMediaTime()) -> [SurfaceCadenceSnapshot] {
        return surfaces.compactMap { $0.presentationMetrics?.snapshot(now: now) }
    }

    // MARK: - 换表面那一帧的交接（需求方2026-09-18「点击气球时闪烁一次」）

    /// 诊断/测试用：上一次提交时每张表面各画了哪些气球（`ClickFlickerTests`按这个判交接）。
    private(set) var lastFrameAssignment: [String: [BalloonID]] = [:]
    /// 诊断/测试用：上一次提交时各表面的实际提交顺序（原子换层要求「先加后清」）。
    private(set) var lastCommitOrder: [String] = []

    /// 每帧每只球只进其当前表面的分派表。旧的双表面交接会让两个半透明窗口同帧绘制同一只球，
    /// 造成需求方实机观察到的透明度加倍，因此不保留可切回该路径的开关。
    /// 两张CAMetalLayer不能同步呈现；换层时仍先提交拿到球的表面，再清交出球的表面。

    /// 当前帧的唯一表面分派。`surfaceKey`由实际显示器与层级选择提供，未找到表面的球跳过。
    static func balloonsBySurface(_ balloons: [BalloonSnapshot], registeredShapes: Set<String>,
                                  surfaceKey: (BalloonSnapshot) -> String?) -> [String: [BalloonSnapshot]] {
        var result: [String: [BalloonSnapshot]] = [:]
        for balloon in balloons where registeredShapes.contains(balloon.shape.rawValue) {
            guard let key = surfaceKey(balloon) else { continue }
            result[key, default: []].append(balloon)
        }
        return result
    }

    /// 这一帧各表面的提交顺序：**先提交拿到球的表面，再提交交出球的表面**（原子换层的另一半）。
    ///
    /// 纯函数，入参是「上一帧的分派」与「这一帧的分派」（键是`显示器/层级`）。
    /// 排序稳定：没有换层发生时返回的就是原下标序，逐位等于改前。
    static func surfaceCommitOrder(keys: [String], previous: [String: [BalloonID]],
                                   current: [String: [BalloonID]]) -> [Int] {
        func rank(_ key: String) -> Int {
            let before = Set(previous[key] ?? [])
            let after = Set(current[key] ?? [])
            if !after.subtracting(before).isEmpty { return 0 }   // 这一帧拿到了球：先提交
            if !before.subtracting(after).isEmpty { return 2 }   // 这一帧交出了球：后提交
            return 1
        }
        return keys.indices.sorted { a, b in
            let ra = rank(keys[a]), rb = rank(keys[b])
            return ra == rb ? a < b : ra < rb
        }
    }

    /// Sweep history belongs to the solver, not the current window image.
    static func samePresentedWindows(_ current: [WindowObstacle], as previous: [WindowObstacle]) -> Bool {
        current.elementsEqual(previous) { a, b in
            a.id == b.id && a.frame == b.frame && a.cornerRadius == b.cornerRadius
                && a.layer == b.layer && a.blocksAllBalloonLayers == b.blocksAllBalloonLayers
        }
    }

    /// 「不提交相同帧」（§4，决策184排期批二）：与上一次实际提交的内容逐位比较，相同则整帧跳过
    /// （连`nextDrawable`都不取，静止时GPU完全不工作）。只比较`render(_:displays:)`真正读取的
    /// 三样东西——`WorldSnapshot.balloons`/`connections`都是`Equatable`（顶点/颜色/层级/λ等全字段
    /// 参与比较），窗口则只比较当前绘制属性；`tick`/`simTime`故意不参与比较——
    /// §3「静止时降频」为了绕开子步数暴涨会让世界内部时钟继续走，这两个字段因此逐帧变化，
    /// 但视觉上什么都没变过。`nil`表示"还没提交过第一帧"，这时必须走一次完整路径。
    private var lastRenderedBalloons: [BalloonSnapshot]?
    private var lastRenderedConnections: [ConnectionSnapshot] = []
    private var lastRenderedWindows: [WindowObstacle] = []
    private var lastRenderedWindowColors: [Int: SIMD3<Float>] = [:]
    /// 诊断/测试用的计数器（`SameFrameSkipTests`）：因为内容与上一帧逐位相同而跳过的帧数、
    /// 与实际提交的帧数。
    private(set) var skippedIdenticalFrameCount = 0
    private(set) var committedFrameCount = 0
    /// 连续跳过的次数（用来触发下面的强制提交上限）；只要提交了一帧（不管是正常提交还是被
    /// 上限强制提交）就清零。
    private var consecutiveIdenticalFrameSkips = 0
    /// 「相同帧跳过」的兜底（回归修复，决策184排期批二）：`render(_:displays:)`只比较它的三个
    /// 直接输入（`balloons`/`connections`/`windows`），但影响画面的输入不止这些——选中集合的
    /// 描边、框选矩形、光照/材质/图案配置、显示比例、表面重建都不在这三者里。这些入口各自在
    /// 改动时调用`invalidateFrameCache()`（见下面`didSet`与`AppDelegate`里的调用点），但为了防止
    /// 漏接某个入口导致画面永久卡住，这里再加一层朴素的兜底：连续跳过超过这个次数就无论如何
    /// 强制提交一帧。60次约等于`frameTick`满速（60 Hz）下的1秒——idle档渲染频率更低时自愈
    /// 所需的实际时间会更长，但仍然是有限的，不会永远不刷新。
    static let maxConsecutiveIdenticalFrameSkips = 60
    /// 诊断：当前表面数与「每个表面的Metal层都绑了设备」。切换显示器选择后气球整个消失时用它定位
    /// （需求方2026-09-16：关掉「仅在主显示器上运行」后气球全没了，重开应用才恢复）。
    var debugSurfaceReport: (count: Int, allHaveDevice: Bool) {
        (surfaces.count, surfaces.allSatisfy { $0.metalLayer.device != nil })
    }

    /// 诊断：把每张表面的全部可观测量抓成纯值（`DisplayDiagnostics`用）。
    var surfaceProbes: [SurfaceProbe] {
        surfaces.map { s in
            SurfaceProbe(displayID: s.displayID, layer: s.layer, screenFrame: s.screenFrame,
                         windowFrame: s.window.frame, windowIsVisible: s.window.isVisible,
                         windowLevel: s.window.level.rawValue,
                         ignoresMouseEvents: s.window.ignoresMouseEvents,
                         hasMetalDevice: s.metalLayer.device != nil,
                         metalDeviceName: s.metalLayer.device?.name ?? "nil",
                         drawableSize: s.metalLayer.drawableSize,
                         metalLayerFrame: s.metalLayer.frame,
                         contentsScale: Double(s.metalLayer.contentsScale),
                         hadContent: s.hadContent)
        }
    }

    /// 气球（或连接线、窗口边缘光）画到哪张表面：与`DisplayDiagnostics.surfaceIndex`同一份判据。
    /// 退回分支（质心不在任何同层级表面里、只好用第一张）会被诊断标成致命项，因为那等于画到屏幕外。
    private func surfaceIndex(centerPoints: NSPoint, layer: BalloonLayer) -> Int? {
        DisplayDiagnostics.surfaceIndex(centerPoints: centerPoints, layer: layer, surfaces: surfaces).index
    }
    /// Metal渲染管线（无可用设备时为nil，退回占位绘制）。
    private(set) var renderer: BalloonRenderer?
    init(presentationEnabled: Bool = true, rendererFactory: () -> BalloonRenderer? = { BalloonRenderer() }) {
        renderer = presentationEnabled ? rendererFactory() : nil
    }
    /// 窗口作为光源与窗口边缘光照的开关（需求4.2.3.3，由设置注入）。
    /// 全局光源（未开启窗口取色时的默认照明，需求方2026-09-16）：屏幕左上角。
    /// 这几个都带`didSet`调`invalidateFrameCache()`（回归修复，决策184排期批二）：它们改变画面，
    /// 但不在`render(_:displays:)`"相同帧跳过"比较的三个输入（`balloons`/`connections`/`windows`）
    /// 里，不invalidate的话在世界静止期间改光照/EDR开关，画面会卡在改之前的样子直到气球再动。
    var globalLightEnabled = true { didSet { invalidateFrameCache() } }
    var globalLightIntensity = 0.9 { didSet { invalidateFrameCache() } }
    var windowsAsLightSources = false {
        didSet {
            if !windowsAsLightSources { windowSampler.invalidateSamplingTarget() }
            invalidateFrameCache()
        }
    }
    var windowLightColorMultiplier: Double {
        get { windowSampler.colorMultiplier }
        set {
            guard windowSampler.colorMultiplier != newValue else { return }
            windowSampler.colorMultiplier = newValue
            invalidateFrameCache()
        }
    }
    var windowLighting = false { didSet { invalidateFrameCache() } }
    /// EDR高光开关（需求方2026-09-16排队，决策184渲染侧待办）：默认关。由`AppDelegate`按
    /// `AppSettings.edrHighlightsEnabled`注入（与`windowLighting`同一模式），`rebuild(displays:)`
    /// 新表面与现有表面的下一 drawable 均使用这个值决定像素格式。保持现有sRGB编码着色链，使用
    /// extendedSRGB并省略只适用于线性母版输入的HDR10元数据。实际可用亮度范围取决于
    /// 当前显示器与环境，不按机型推断。最终桌面合成效果仍需实机验收。
    var edrHighlightsEnabled = false {
        didSet {
            if oldValue != edrHighlightsEnabled { refreshEDRSurfaceFormats() }
            invalidateFrameCache()
        }
    }
    /// 高光微闪开关（R21）：默认关。同步到 `BalloonRenderer.sparkleHighlightsEnabled`。
    var sparkleHighlightsEnabled = false {
        didSet {
            guard oldValue != sparkleHighlightsEnabled else { return }
            renderer?.sparkleHighlightsEnabled = sparkleHighlightsEnabled
            invalidateFrameCache()
        }
    }

    /// Main-thread drawable configuration only: never rebuild/show windows or
    /// change display mapping, hidden intent, cadence meters or input identity.
    private func refreshEDRSurfaceFormats() {
        precondition(Thread.isMainThread)
        let format: MTLPixelFormat = edrHighlightsEnabled ? .rgba16Float : .bgra8Unorm
        for surface in surfaces { Self.configureMetalFormat(surface.metalLayer, pixelFormat: format) }
        if let metal = r141PreviewMetal { Self.configureMetalFormat(metal, pixelFormat: format) }
    }

    /// A format change applies to subsequent drawables, not already acquired
    /// textures. The renderer selects its pipeline from each actual texture.
    private static func configureMetalFormat(_ metal: CAMetalLayer, pixelFormat: MTLPixelFormat) {
        metal.pixelFormat = pixelFormat
        metal.wantsExtendedDynamicRangeContent = pixelFormat == .rgba16Float
        // Preserve the existing encoded-sRGB shader convention, not linear HDR10.
        metal.colorspace = pixelFormat == .rgba16Float
            ? CGColorSpace(name: CGColorSpace.extendedSRGB) : nil
        metal.edrMetadata = nil
    }
    private let windowSampler = WindowLightSampler()
    var onWindowLightColorsChanged: (() -> Void)?
    /// 当前节能档位，转发给窗口取色（决策184 §1.1）。`idle`及以上时`WindowLightSampler`停止抓屏。
    /// 由`AppDelegate.reevaluatePower()`写；只在主线程写，`WindowLightSampler`那侧自己上锁。
    /// **不要**加`didSet { invalidateFrameCache() }`：档位变化本身不改画面，加了会把`idle`档下
    /// 省下来的提交又还回去。
    var powerLevel: PowerLevel = .full
    private var consecutiveEmptyDraws = 0
    private var missingSurfaceFrames = 0
    private var reportedMissingSurfaces = false
    private var reportedDrawFailure = false
    /// 本帧的窗口障碍物（渲染阶段的窗口矩形外投影要用，指引3.2第12条）。
    var windows: [WindowObstacle] = []
    // The current point-to-world mapping needs a matching accepted tracker table.
    // Legacy callers retain their existing ready default.
    var pointerMappingReady = true
    private lazy var pointerOcclusion = PointerWindowOcclusion { [weak self] in
        // A valid admitted gesture still owns its matching continuation/end.
        // New presses are independently vetoed by newPressAllowed while stale.
        guard !(self?.router?.capturesRegardlessOfHit ?? false) else { return }
        self?.releaseClickCapture()
        self?.r141PreviewWindow?.ignoresMouseEvents = true
    }
    var pointerWindowSnapshot: PointerWindowSnapshot { pointerOcclusion.snapshot }
    @discardableResult
    func updatePointerWindows(_ value: PointerWindowSnapshot) -> Bool {
        let previous = pointerWindowSnapshot
        guard pointerOcclusion.update(value) else { return false }
        guard let router, router.activeMarquee != nil, pointerMappingReady else { return true }
        let now = ProcessInfo.processInfo.systemUptime
        if value.isCurrent(at: now),
           !previous.isCurrent(at: now) || value.regions != previous.regions || value.dockRegions != previous.dockRegions {
            router.refreshMarqueeSelection()
        }
        return true
    }
    /// The visible Dock and ordinary point rectangles share one tracker sample.
    private var dockClickRegions: [NSRect] { pointerWindowSnapshot.dockRegions }
    /// 交互分发（P4）。
    let futurePressureCancellation = PressureHostCancellationClock()
    private var pressureViews: [(view: InteractiveView, previous: NSPressureConfiguration?)] = []
    /// Live Force Touch output callback wired by `AppDelegate` into `SolverV3RuntimeWorld` & renderer visual height.
    var onPressureOutput: ((BalloonID, PressureOutput) -> Void)?

    @MainActor
    func prepareFuturePressureHostForSettings() throws -> AppKitPressureHost<BalloonID> {
        var views: [InteractiveView] = []
        if nativeDesktopRequested {
            views = surfaces.compactMap { surface in
                guard surface.probeLayer != .behind, surface.window.isVisible else { return nil }
                return surface.window.contentView as? InteractiveView
            }
        }
        if views.isEmpty, let window = r141PreviewWindow, window.isVisible,
           let view = window.contentView as? InteractiveView {
            views = [view]
        }
        guard !views.isEmpty, let router else {
            throw IPCError("当前没有可绑定的气球画布；此操作不会自行显示窗口。")
        }
        invalidateFuturePressure()
        let host = try AppKitPressureHost<BalloonID>(owner: UUID(), surface: UUID(),
            cancellationClock: futurePressureCancellation, sink: { [weak self] target, output, _ in
                self?.onPressureOutput?(target, output)
            })
        host.currentHold = { [weak router] in router?.currentPressureHold }
        // All interactive overlays use the same input router and gesture owner.
        pressureViews = views.map { ($0, $0.pressureConfiguration) }
        let policy = NSPressureConfiguration(pressureBehavior: .primaryGeneric)
        for view in views { view.pressureConfiguration = policy }
        futurePressureHost = host
        router.pressureGestureChanged = { [weak host] observation in
            MainActor.assumeIsolated { host?.observe(observation) }
        }
        return host
    }

    @MainActor
    private func restoreFuturePressureViewPolicy() {
        for entry in pressureViews { entry.view.pressureConfiguration = entry.previous }
        pressureViews.removeAll()
    }

    func invalidateFuturePressure() {
        precondition(Thread.isMainThread)
        MainActor.assumeIsolated {
        futurePressureCancellation.revoke()
        restoreFuturePressureViewPolicy()
        let old = futurePressureHost
        futurePressureHost = nil
        old?.invalidate() // remove owner before a sink can reenter
    
        }
    }
    func retireFuturePressure(cancelledEpoch: UUID) {
        precondition(Thread.isMainThread)
        MainActor.assumeIsolated {
        guard let host = futurePressureHost, host.cancellationEpoch == cancelledEpoch else { return }
        restoreFuturePressureViewPolicy()
        futurePressureHost = nil
        host.invalidate()
    
        }
    }
    func tickFuturePressure() {
        precondition(Thread.isMainThread)
        MainActor.assumeIsolated { futurePressureHost?.tick() 
        }
    }
    private(set) var futurePressureHost: AppKitPressureHost<BalloonID>?
    private func pressureHost(for view: NSView) -> AppKitPressureHost<BalloonID>? {
        pressureViews.contains { $0.view === view } ? futurePressureHost : nil
    }
    private func retirePressureOutside(_ view: NSView) {
        guard futurePressureHost != nil, pressureHost(for: view) == nil else { return }
        invalidateFuturePressure()
    }

    weak var router: InputRouter? {
        didSet {
            // The App reassigns its one router whenever the desktop becomes
            // visible; only a different router owns a different gesture stream.
            if router !== oldValue { invalidateFuturePressure() }
            router?.visibleConnectionAt = { [weak self] in self?.connection(at: $0) }
            router?.visibleScopedConnectionAt = { [weak self] in self?.scopedConnection(at: $0) }
            router?.isBalloonVisibleAt = { [weak self] point, balloon in
                guard let self, let router = self.router,
                      Self.layerIsVisible(balloon.layer, at: router.toWorld(point), windows: self.windows,
                                          screenPoint: point, pointerWindows: self.pointerWindowSnapshot) else { return false }
                if let preview = self.r141PreviewWindow, preview.isVisible {
                    return preview.frame.contains(point)
                }
                return self.drawnSurfaceFrame(balloon, pointsToMeters: router.pointsToMeters)?.contains(point) ?? false
            }
            router?.visibleMarqueeRects = { [weak self] in
                self?.pointerWindowSnapshot.uncoveredMarqueeRects($0) ?? []
            }
            router?.visibleMarqueeSurface = { [weak self] balloon in
                guard let self, let router = self.router else { return nil }
                if let preview = self.r141PreviewWindow, preview.isVisible { return preview.frame }
                return self.drawnSurfaceFrame(balloon, pointsToMeters: router.pointsToMeters)
            }
            router?.allowsNewPress = { [weak self] point in
                guard let self else { return false }
                return Self.newPressAllowed(surfaces: self.surfaces, screenPoint: point,
                                            dockRegions: self.dockClickRegions, dockEdge: DockGeometry.currentEdge(),
                                            pointerMappingReady: self.pointerMappingReady,
                                            pointerWindows: self.pointerWindowSnapshot)
            }
        }
    }
    static let connectionHitRadiusPoints = 4.0

    static func layerIsVisible(_ layer: BalloonLayer, at point: Vector2, windows: [WindowObstacle],
                               screenPoint: NSPoint? = nil, pointerWindows: PointerWindowSnapshot? = nil,
                               now: Double = ProcessInfo.processInfo.systemUptime) -> Bool {
        guard layer == .behind else { return true }
        if let pointerWindows {
            guard pointerWindows.isCurrent(at: now), let screenPoint,
                  let regions = pointerWindows.regions else { return false }
            return !regions.contains { $0.contains(screenPoint) }
        }
        return !windows.contains { $0.layer == .normal && $0.frame.contains(point) }
    }

    static func newPressAllowed(surfaces: [SurfaceProbeLike], screenPoint: NSPoint,
                                dockRegions: [NSRect], dockEdge: DockGeometry.Edge,
                                pointerMappingReady: Bool = true,
                                pointerWindows: PointerWindowSnapshot? = nil,
                                now: Double = ProcessInfo.processInfo.systemUptime) -> Bool {
        guard pointerMappingReady, pointerWindows?.isCurrent(at: now) ?? true else { return false }
        let protected = dockRegions + DockGeometry.triggerRects(screens: surfaces.map(\.probeScreenFrame), edge: dockEdge)
        return !protected.contains { $0.contains(screenPoint) }
    }

    /// A balloon's desktop geometry is clipped to the same screen selected for drawing.
    static func balloonSurfaceFrame(_ balloon: BalloonSnapshot, pointsToMeters: Double,
                                    surfaces: [SurfaceProbeLike]) -> NSRect? {
        guard pointsToMeters.isFinite, pointsToMeters > 0 else { return nil }
        let center = NSPoint(x: Double(balloon.centroid.x) / pointsToMeters,
                             y: Double(balloon.centroid.y) / pointsToMeters)
        return DisplayDiagnostics.surfaceIndex(centerPoints: center, layer: balloon.layer, surfaces: surfaces)
            .index.map { surfaces[$0].probeScreenFrame }
    }

    /// Input follows the draw: a balloon whose new surface failed to draw is still shown on the
    /// surface that last drew it (`render` holds the handover), so hit and box selection use that screen.
    private func drawnSurfaceFrame(_ balloon: BalloonSnapshot, pointsToMeters: Double) -> NSRect? {
        if let key = lastFrameAssignment.first(where: { $0.value.contains(balloon.id) })?.key,
           let surface = surfaces.first(where: { "\($0.displayID)/\($0.layer.rawValue)" == key }) {
            return surface.screenFrame
        }
        return Self.balloonSurfaceFrame(balloon, pointsToMeters: pointsToMeters, surfaces: surfaces)
    }

    static func balloonSurfaceContains(_ balloon: BalloonSnapshot, screenPoint: NSPoint,
                                       pointsToMeters: Double, surfaces: [SurfaceProbeLike]) -> Bool {
        balloonSurfaceFrame(balloon, pointsToMeters: pointsToMeters, surfaces: surfaces)?.contains(screenPoint) ?? false
    }

    /// Ropes render once, on A's layer and A's chosen display. Hit only that clipped surface, in draw order.
    static func visibleConnectionHit(snapshot: WorldSnapshot, surfaces: [SurfaceProbeLike], screenPoint: NSPoint,
                                     worldPoint: Vector2, pointsToMeters: Double, windows: [WindowObstacle],
                                     dockRegions: [NSRect] = [], dockEdge: DockGeometry.Edge = .bottom,
                                     pointerWindows: PointerWindowSnapshot? = nil,
                                     now: Double = ProcessInfo.processInfo.systemUptime) -> ConnectionSnapshot? {
        visibleConnectionProjection(snapshot: snapshot, surfaces: surfaces, screenPoint: screenPoint,
            worldPoint: worldPoint, pointsToMeters: pointsToMeters, windows: windows, dockRegions: dockRegions,
            dockEdge: dockEdge, pointerWindows: pointerWindows, now: now)?.connection
    }

    static func visibleConnectionProjection(snapshot: WorldSnapshot, surfaces: [SurfaceProbeLike], screenPoint: NSPoint,
                                            worldPoint: Vector2, pointsToMeters: Double, windows: [WindowObstacle],
                                            dockRegions: [NSRect] = [], dockEdge: DockGeometry.Edge = .bottom,
                                            pointerWindows: PointerWindowSnapshot? = nil,
                                            now: Double = ProcessInfo.processInfo.systemUptime)
        -> (connection: ConnectionSnapshot, projection: ConnectionHitTest.SegmentProjection)? {
        guard pointsToMeters.isFinite, pointsToMeters > 0,
              newPressAllowed(surfaces: surfaces, screenPoint: screenPoint,
                              dockRegions: dockRegions, dockEdge: dockEdge,
                              pointerWindows: pointerWindows, now: now) else { return nil }
        let hit = BalloonHitTest.topmostBalloon(in: snapshot.balloons,
                                                point: SIMD2(Float(worldPoint.x), Float(worldPoint.y))) {
            balloonSurfaceContains($0, screenPoint: screenPoint, pointsToMeters: pointsToMeters, surfaces: surfaces)
                && layerIsVisible($0.layer, at: worldPoint, windows: windows, screenPoint: screenPoint,
                                  pointerWindows: pointerWindows, now: now)
        }
        if hit != nil { return nil }
        for layer in BalloonHitTest.layerOrder {
            for connection in snapshot.connections.reversed() where connection.isActive && connection.id != nil {
                guard let source = snapshot.balloons.first(where: { $0.id == connection.balloonA }), source.layer == layer,
                      source.color.alpha > 0 || (connection.balloonB.flatMap { id in snapshot.balloons.first { $0.id == id } }?.color.alpha ?? 0) > 0 else { continue }
                let center = NSPoint(x: Double(source.centroid.x) / pointsToMeters, y: Double(source.centroid.y) / pointsToMeters)
                guard let index = DisplayDiagnostics.surfaceIndex(centerPoints: center, layer: layer, surfaces: surfaces).index,
                      surfaces[index].probeScreenFrame.contains(screenPoint), layerIsVisible(layer, at: worldPoint, windows: windows,
                          screenPoint: screenPoint, pointerWindows: pointerWindows, now: now) else { continue }
                if let projection = ConnectionHitTest.nearestSegment(in: connection, to: worldPoint,
                    tolerance: connectionHitRadiusPoints * pointsToMeters, isPointVisible: { point in
                        let screen = NSPoint(x: point.x / pointsToMeters, y: point.y / pointsToMeters)
                        return surfaces[index].probeScreenFrame.contains(screen) && layerIsVisible(layer, at: point, windows: windows,
                            screenPoint: screen, pointerWindows: pointerWindows, now: now)
                    }) { return (connection, projection) }
            }
        }
        return nil
    }

    private func connection(at screenPoint: NSPoint) -> ConnectionSnapshot? {
        scopedConnection(at: screenPoint)?.connection
    }

    var connectionHitState: (() -> ConnectionInteractionState)?

    private func scopedConnection(at screenPoint: NSPoint) -> ConnectionPointerHit? {
        guard let router else { return nil }
        let state: ConnectionInteractionState
        if let read = connectionHitState ?? router.connectionState {
            state = read()
            guard state.scope != nil else { return nil }
        } else { state = .init(snapshot: router.snapshot(), scope: router.connectionScope()) }
        guard let snapshot = state.snapshot, !snapshot.connections.isEmpty,
              let hit = Self.visibleConnectionProjection(snapshot: snapshot, surfaces: surfaces, screenPoint: screenPoint,
                                          worldPoint: router.toWorld(screenPoint), pointsToMeters: router.pointsToMeters,
                                          windows: windows, dockRegions: dockClickRegions, dockEdge: DockGeometry.currentEdge(),
                                          pointerWindows: pointerWindowSnapshot) else { return nil }
        return .init(connection: hit.connection, scope: state.scope, projection: hit.projection)
    }

    /// 渲染层自己发现「画不出来」时请上层抓一份显示器状态快照并落盘（决策137的后续）。
    /// 渲染层看不到设置与世界快照，所以只报原因，由`AppDelegate`组装。
    var onDiagnosticNeeded: ((String) -> Void)?
    /// 截图窗口选择器避让标记（由 `ScreenshotUIMonitor` 驱动）：系统内置截图（⌘⇧4+空格 / ⌘⇧5）激活时，
    /// 将 `.normal` / `.front` 层临时降至 `desktopWindow + 1`（应用窗口之后、桌面壁纸之上，保持可见与可截屏），
    /// 让窗口选择器准确选中应用窗口，同时桌面区域气球在截图中仍保持可见。
    private(set) var capturePickerYieldActive = false
    /// 菜单展开让位标记：应用右键菜单或状态栏菜单（level 101）打开时，临时将 `.normal`/`.front` 降至菜单下方，
    /// 避免气球盖住菜单项。
    private(set) var menuOverlayYieldActive = false

    func setCapturePickerYield(_ active: Bool) {
        guard capturePickerYieldActive != active else { return }
        capturePickerYieldActive = active
        if active { releaseClickCapture() }
        applyEffectiveWindowLevels()
    }

    func setMenuOverlayYield(_ active: Bool) {
        guard menuOverlayYieldActive != active else { return }
        menuOverlayYieldActive = active
        applyEffectiveWindowLevels()
    }

    private func applyEffectiveWindowLevels() {
        for s in surfaces {
            let target = LayerManager.effectiveWindowLevel(
                for: s.layer,
                capturePickerYield: capturePickerYieldActive,
                menuYield: menuOverlayYieldActive
            )
            if s.window.level != target {
                s.window.level = target
            }
        }
    }

    /// Snipaste 2.11.3 的 `WindowDetector_mac` 会跳过 `kCGWindowLayer >= 103` 的窗口（见 `reference-mac-app` 实测）。
    /// 将 `.normal` / `.front` 设为 103 / 104 且保持 `sharingType = .readOnly`，既避免抢占 Snipaste 窗口选择器，
    /// 又能在 Snipaste 与全屏/区域截图中完整显示气球。
    static let normalOverlayLevel = NSWindow.Level(rawValue: 103)
    static let frontOverlayLevel = NSWindow.Level(rawValue: 104)
    static let captureYieldLevel = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopWindow)) + 1)

    static func windowLevel(for layer: BalloonLayer) -> NSWindow.Level {
        switch layer {
        case .behind: return captureYieldLevel
        case .normal: return normalOverlayLevel
        case .front: return frontOverlayLevel
        }
    }

    static func effectiveWindowLevel(for layer: BalloonLayer, capturePickerYield: Bool, menuYield: Bool) -> NSWindow.Level {
        if capturePickerYield {
            return captureYieldLevel
        }
        if menuYield {
            switch layer {
            case .behind: return captureYieldLevel
            case .normal: return .floating
            case .front: return NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.statusWindow)) - 1)
            }
        }
        return windowLevel(for: layer)
    }

    /// 资产注册：世界与渲染器各建一份（渲染器额外建轮廓细分网格与索引缓冲）。
    /// 注册新资产可能让此前因为「形状未注册」而画不出来的气球从此刻起可以画了（`render(_:displays:)`
    /// 按`renderer.registeredShapes`过滤）——即使`snapshot.balloons`本身没变，可画性变了，
    /// 要作废缓存（回归修复，决策184排期批二）。

    func register(asset: BalloonMeshAsset) {
        renderer?.register(asset: asset)
        invalidateFrameCache()
    }

    /// 覆盖层用的`CAMetalLayer`。
    ///
    /// **必须绑定Metal设备**：不设`device`时`nextDrawable()`一律返回nil（系统日志里是
    /// 「[CAMetalLayer nextDrawable] returning nil because device is nil」），于是每帧绘制都被静默跳过、
    /// 屏幕上一只气球也看不到。离屏纹理路径不走`nextDrawable`，所以离屏预览、GPU基准与全部测试都正常，
    /// 这个缺陷从决策81落地起一直没暴露，直到需求方2026-09-16从Finder启动才发现（决策98）。
    ///
    /// `pixelFormat`默认`.bgra8Unorm`（既有测试`RenderSurfaceTests.testMetalLayerFactoryBindsDevice`
    /// 钉着这个默认值不能变）；EDR高光开启时`makeSurface`会传`.rgba16Float`。**这是像素格式的唯一
    /// 事实来源**：`BalloonRenderer.draw(texture:...)`不单独存一份「EDR开没开」，而是照读
    /// `layer.nextDrawable()!.texture.pixelFormat`来选管线（决策184EDR渲染侧待办），
    /// 所以这里传什么、渲染管线就用什么，两边不可能对不上。
    static func makeMetalLayer(device: MTLDevice?, bounds: NSRect, scale: CGFloat,
                               pixelFormat: MTLPixelFormat = .bgra8Unorm) -> CAMetalLayer {
        let metal = CAMetalLayer()
        metal.device = device ?? MTLCreateSystemDefaultDevice()
        metal.frame = bounds
        metal.isOpaque = false
        configureMetalFormat(metal, pixelFormat: pixelFormat)
        metal.framebufferOnly = true
        metal.contentsScale = scale
        metal.drawableSize = CGSize(width: bounds.width * scale, height: bounds.height * scale)
        return metal
    }

    /// 供渲染管线取用的Metal层（每显示器每层一个）。
    func metalLayer(displayID: Int, layer: BalloonLayer) -> CAMetalLayer? {
        surfaces.first { $0.displayID == displayID && $0.layer == layer }?.metalLayer
    }

    /// 「中止」与「重启渲染」（需求4.1.4.1）：销毁全部覆盖表面与Metal资源。
    /// 断屏时也走这条（§4「显示器断开时释放该屏的表面」，`AppDelegate.screensChanged()`）。
    func teardown() {
        windowSampler.invalidateSamplingTarget()
        nativeDesktopVisible = false
        nativeDesktopRequested = false
        nativeDesktopSubmittedSurfaces = 0
        r141LastRenderSucceeded = false
        invalidateFuturePressure()
        diagnosticGeneration += 1
        surfaces.forEach { $0.presentationMetrics?.invalidate(); $0.window.orderOut(nil) }
        surfaces.removeAll()
        // 新表面重建后第一帧必须整个走完（哪怕内容与断屏前逐位相同），否则新层还没画过
        // 任何东西就被「相同帧跳过」拦住，屏幕上会一直是空的。
        invalidateFrameCache()
        resetSurfaceHandover()
    }

    func rebuild(displays: DisplayManager) {
        windowSampler.invalidateSamplingTarget()
        // A headless initialization must never reach makeSurface/orderFront,
        // including through the ordinary render path's self-healing branch.
        guard !LiquidReleaseBootstrap.isHeadless else { return }
        invalidateFuturePressure()
        diagnosticGeneration += 1
        surfaces.forEach { $0.presentationMetrics?.invalidate(); $0.window.orderOut(nil) }
        surfaces.removeAll()
        for screen in displays.selectedScreens {
            let id = Int(displays.displayID(of: screen))
            for layer in BalloonLayer.allCases {
                surfaces.append(makeSurface(screen: screen, displayID: id, layer: layer))
            }
        }
        // 理由同`teardown()`：新表面是空的，不能被「相同帧跳过」拦住第一帧。
        invalidateFrameCache()
        resetSurfaceHandover()
    }

    /// 让下一帧强制走完整提交路径，不管内容跟上一帧比起来是否逐位相同（回归修复，决策184排期批二）。
    ///
    /// 「相同帧跳过」只比较`render(_:displays:)`的三个直接输入——`WorldSnapshot.balloons`/
    /// `connections`与`windows`——但影响最终画面的输入不止这些：选中集合的多选描边（如果某条
    /// 路径不经`WorldCommand.selectionChanged`就改了选中状态）、框选矩形、光照/材质/图案配置、
    /// 显示比例（`pointsPerMeter`）、`surfaces`本身的重建，都不在这三者的比较范围内。这些入口各自
    /// 在改动时调用这个方法（`globalLightEnabled`等属性的`didSet`、`showMarquee`、`register(asset:)`、
    /// `teardown`/`rebuild`，以及`AppDelegate.settingsChanged`末尾的无条件调用），逼下一次`render`
    /// 跳过"看起来没变"这一步、老老实实画一次。是幂等的：连续调用多次也只是让下一帧多余地整帧提交，
    /// 不会有副作用；调用本身不触发渲染，只在下一次`render(_:displays:)`被调用时才真正生效。
    func invalidateFrameCache() {
        lastRenderedBalloons = nil
        consecutiveIdenticalFrameSkips = 0
    }

    /// 表面被销毁重建后，上一帧的分派记录作废。
    /// `teardown()`/`rebuild(displays:)`都要调。
    private func resetSurfaceHandover() {
        lastFrameAssignment.removeAll()
    }

    /// 覆盖层是否在当前Space可见（§4「切到别的Space降到idle」判据用，`NSWindow.isOnActiveSpace`）。
    /// 没有表面时（断屏/中止）按"不可见"处理——不需要因为看不见的东西而保持`full`。
    var isOnActiveSpace: Bool {
        surfaces.contains { $0.window.isOnActiveSpace }
    }

    /// 节能模式「冻结并隐藏」用（§1.1`frozenHidden`，批三）：只把覆盖窗口本身隐藏/放回，
    /// **不碰`surfaces`数组或Metal层**——与`teardown()`/`rebuild(displays:)`（`released`用，
    /// 真正销毁并重建表面）是两个不同代价的操作：`frozenHidden`要能快速、无损地往返
    /// （节能模式的四档里只有`released`是不可逆的一档，见方案§1.1），`orderOut`/
    /// `orderFrontRegardless`是幂等的，重复调用不会有副作用。
    func setOverlayHidden(_ hidden: Bool) {
        if hidden { invalidateFuturePressure() }
        for s in surfaces {
            if hidden { s.window.orderOut(nil) } else { s.window.orderFrontRegardless() }
        }
    }

    /// 测试专用：建表面时不把覆盖窗口调到最前。
    ///
    /// 为什么要这个开关：`DisplayRebuildTests`／`SameFrameSkipTests`会在**真实屏幕**上走一遍
    /// `rebuild(displays:)`，而`makeSurface`末尾的`orderFrontRegardless()`会把覆盖窗口真的摆上桌面。
    /// 决策106 定的是「测试一律离屏」，需求方又常常在同一台机器上实机测试，测试进程不该往他屏幕上
    /// 放任何窗口。窗口的`frame`在初始化与`setFrame`时就已经定下来，**不依赖有没有上屏**
    /// （2026-09-18 实测：未`orderFront`的窗口读回的`frame`与上屏后一致），所以关掉它不影响
    /// 这几条测试真正要验的东西。唯一的副作用是`NSWindow.isVisible`为假，
    /// 诊断里的`surfaceWindowHidden`会因此报出来，测试侧显式排除这一条。产品路径恒为`false`。
    static var suppressesOrderFrontForTesting = false

    private func makeSurface(screen: NSScreen, displayID: Int, layer: BalloonLayer) -> Surface {
        // 覆盖窗口的矩形口径（2026-09-18 实测，决策179 推测甲**证实**）：
        // `NSWindow(contentRect:styleMask:backing:defer:screen:)`带`screen:`时把`contentRect`
        // 当作**该屏自己的坐标系**（原点在该屏左下）解释，因此传全局矩形等于把屏幕原点加了两遍。
        // 本机上下双屏实测：上屏`frame`是(-462, 1112, 2560×1440)，原写法建出来的窗口落在
        // (-924, 2224)——原点正好翻倍。主屏原点恒为(0, 0)，翻倍等于没动，所以这条缺陷只在副屏上
        // 出现，单屏机器永远复现不了（决策179 当初只能列成推测就是这个原因）。
        //
        // 改法：`contentRect`按文档换成**屏内坐标**（原点(0, 0)、尺寸取该屏），再用`setFrame`
        // 按全局矩形显式钉一次。两步分别实测都能给出与`screen.frame`逐位相同的`frame`
        // （borderless 窗口没有标题栏，frame 与 contentRect 相等，`setFrame`也不会被
        // `constrainFrameRect`挪动）。留着`setFrame`不是冗余：**「窗口 frame 严格等于该屏全局
        // frame」是渲染原点、命中换算与`DisplayDiagnostics.surfaceWindowOffScreen`三处共用的口径**，
        // 写成显式一行比依赖初始化方法的文档解释更不容易再错一次。
        let window = OverlayWindow(contentRect: NSRect(origin: .zero, size: screen.frame.size),
                                   styleMask: [.borderless], backing: .buffered, defer: false, screen: screen)
        window.setFrame(screen.frame, display: false)
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        window.ignoresMouseEvents = true
        window.acceptsMouseMovedEvents = true
        // Q34：跨所有桌面Space同一批气球；不带.fullScreenAuxiliary，原生全屏Space内不显示气球
        window.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        window.sharingType = .readOnly
        window.level = LayerManager.effectiveWindowLevel(
            for: layer,
            capturePickerYield: capturePickerYieldActive,
            menuYield: menuOverlayYieldActive
        )
        let view = InteractiveView(frame: NSRect(origin: .zero, size: screen.frame.size))
        view.manager = self
        view.wantsLayer = true
        view.layer?.backgroundColor = NSColor.clear.cgColor
        let metal = LayerManager.makeMetalLayer(device: renderer?.device, bounds: view.bounds,
                                                scale: screen.backingScaleFactor,
                                                pixelFormat: edrHighlightsEnabled ? .rgba16Float : .bgra8Unorm)
        let marquee = CAShapeLayer()
        marquee.frame = view.bounds
        marquee.fillColor = NSColor.selectedContentBackgroundColor.withAlphaComponent(0.15).cgColor
        marquee.strokeColor = NSColor.selectedContentBackgroundColor.withAlphaComponent(0.85).cgColor
        marquee.lineWidth = 1
        marquee.isHidden = true
        view.layer?.addSublayer(metal)
        view.layer?.addSublayer(marquee)
        window.contentView = view
        // Reconfiguration must not expose a frozen-hidden desktop, even transiently.
        if !LayerManager.suppressesOrderFrontForTesting && powerLevel < .frozenHidden { window.orderFrontRegardless() }
        metal.drawableSize = CGSize(width: view.bounds.width * screen.backingScaleFactor,
                                    height: view.bounds.height * screen.backingScaleFactor)
        return Surface(window: window, metalLayer: metal, marquee: marquee, screenFrame: screen.frame,
                       displayID: displayID, layer: layer,
                       presentationMetrics: FrameCadenceDiagnostics.enabled ? PresentationCadenceMeter(displayID: displayID,
                           layer: layer.rawValue, generation: diagnosticGeneration) : nil)
    }

    /// 点击穿透的纯值判据（需求方2026-09-18 第6条的修复主体）。
    ///
    /// **改前**：`router.shouldCapture`只答「光标下有没有球」，不看那只球在哪一层
    /// （`BalloonHitTest.topmost`的层序是前 → 普通 → 后，后方层的球照样算命中）。
    /// 于是一只退避到窗口**后面**的球，只要光标落在它身上，就会把普通层与前层两张表面的
    /// `ignoresMouseEvents`一起关掉——这两张表面盖在窗口**上面**，点击被它们吃掉、
    /// 进`InputRouter.mouseDown`、`grabBegin`再把球提到前层挡住窗口，松开才回去。
    /// 这就是「后层退避中的气球抢前方窗口点击」。
    ///
    /// **改后**：命中的是后方层的球、且光标点又落在某个普通层窗口里时，这条「因为有球」的理由
    /// 不成立——三张表面全部保持穿透，点击原样落到窗口上。判据只否决这一条理由：
    /// - 普通窗口上方的前层／普通层气球仍可交互；Dock栏体及触发边缘独立优先于所有层的新点击；
    /// - 同一点若前层也有球，`topmost`先返回前层那只，以球为准（需求方口径「同一点前层有球以球为准」）；
    /// - 手势进行中／「连接」拾取模式一律照收（`capturesRegardlessOfHit`），
    ///   否则一个已经开始的拖动会在球跑到窗口后面的那一刻丢掉后续事件。
    ///   右键菜单开着时不在此列：那时手势只剩等菜单回调，按命中收事件，菜单外点到别的 App 直接落到那个 App。
    /// - Dock背景栏与自动隐藏的边缘触发带独立保护，即使Dock障碍物开关关闭也不抢点击。
    /// - 上述Dock保护约束用于新按下的点击；已开始手势保留事件到结束，避免中途断拖。
    /// - 其他窗口表为空且不落入Dock保护区域时仍按既有命中行为收事件。
    ///
    /// 纯值、可离屏单测（`ClickThroughLayerTests`）：输入是表面探针数组、光标的屏幕点与世界点、
    /// 命中层级、普通层窗口表（世界坐标，米），输出是每张表面新的`ignoresMouseEvents`。
    static func clickThroughFlags(surfaces: [SurfaceProbeLike],
                                  screenPoint: NSPoint,
                                  worldPoint: Vector2,
                                  hitLayer: BalloonLayer?,
                                  windows: [WindowObstacle],
                                  capturesRegardlessOfHit: Bool,
                                  dockRegions: [NSRect] = [],
                                  dockEdge: DockGeometry.Edge = .bottom,
                                  pointerMappingReady: Bool = true,
                                  pointerWindows: PointerWindowSnapshot? = nil,
                                  now: Double = ProcessInfo.processInfo.systemUptime) -> [Bool] {
        guard pointerMappingReady,
              capturesRegardlessOfHit || (pointerWindows?.isCurrent(at: now) ?? true) else { return surfaces.map { _ in true } }
        var capture = capturesRegardlessOfHit || hitLayer != nil
        if !capturesRegardlessOfHit {
            let screenFrames = surfaces.map(\.probeScreenFrame)
            let protectedRegions = dockRegions + DockGeometry.triggerRects(screens: screenFrames, edge: dockEdge)
            if protectedRegions.contains(where: { $0.contains(screenPoint) }) { capture = false }
        }
        if !capturesRegardlessOfHit, hitLayer == .behind {
            // 只有普通层窗口才挡得住后方层的球（`WindowObstacle.layer`就是"这个窗口阻挡哪一层"）。
            let covered = !layerIsVisible(.behind, at: worldPoint, windows: windows,
                                         screenPoint: screenPoint, pointerWindows: pointerWindows, now: now)
            if covered { capture = false }
        }
        // New presses belong to the hit surface. Enabling an empty front
        // surface for a normal/behind hit lets it sit above system UI such as
        // Dock even though the drawn balloon itself is below that UI.
        // Behind balloons use the normal surface as their interactive proxy.
        let pressSurface: BalloonLayer? = hitLayer == .behind ? .normal : hitLayer
        return surfaces.map { s in
            let ownsInput = capturesRegardlessOfHit || s.probeLayer == pressSurface
            let interactive = capture && ownsInput && s.probeLayer != .behind
                && s.probeScreenFrame.contains(screenPoint)
            return !interactive
        }
    }

    // Held interactions do not need a hit test: capture is unconditional for the current screen.
    static func captureHitLayer(capturesRegardlessOfHit: Bool, rope: () -> BalloonLayer?,
                                balloon: () -> BalloonLayer?) -> BalloonLayer? {
        guard !capturesRegardlessOfHit else { return nil }
        return balloon() ?? rope()
    }

    /// 点击穿透（P4）：光标落在气球上（或手势进行中）时才让覆盖窗口收事件，其余时刻完全穿透，
    /// 「不在气球上」的拖动照常走系统原生动作（需求4.1.1）。只对普通层与前方层开；后方层在窗口之下，不接受交互。
    /// 分层判据见`clickThroughFlags`。
    func updateClickThrough(at screenPoint: NSPoint) {
        guard pointerMappingReady else { releaseClickCapture(); return }
        guard let router else { return }
        guard router.isCurrentWorldPresented() else { releaseClickCapture(); return }
        let capturesRegardlessOfHit = router.capturesRegardlessOfHit
        guard capturesRegardlessOfHit || pointerWindowSnapshot.isCurrent() else { releaseClickCapture(); return }
        let hitLayer = Self.captureHitLayer(capturesRegardlessOfHit: capturesRegardlessOfHit,
            rope: { connection(at: screenPoint).flatMap { connection in
                router.snapshot()?.balloons.first { $0.id == connection.balloonA }?.layer
            } }, balloon: { router.balloonLayer(at: screenPoint) })
        let flags = LayerManager.clickThroughFlags(surfaces: surfaces,
                                                   screenPoint: screenPoint,
                                                   worldPoint: router.toWorld(screenPoint),
                                                   hitLayer: hitLayer,
                                                   windows: windows,
                                                   capturesRegardlessOfHit: capturesRegardlessOfHit,
                                                   dockRegions: dockClickRegions,
                                                   dockEdge: DockGeometry.currentEdge(),
                                                   pointerMappingReady: pointerMappingReady,
                                                   pointerWindows: pointerWindowSnapshot)
        for (s, ignores) in zip(surfaces, flags) {
            if s.window.ignoresMouseEvents != ignores { s.window.ignoresMouseEvents = ignores }
        }
    }

    /// 无条件把三张表面全部放回「穿透」（轨八，需求方2026-09-18 第21条后半）。
    ///
    /// **这是「设置窗口挡住别的应用点击」那一条的修复落点**。`updateClickThrough`在正常运行时
    /// 每帧被`frameTick`调一次，全局鼠标监视器只是让离开气球时反应更快——而`addGlobalMonitorForEvents`
    /// **只收其他应用的事件**：覆盖窗口一旦变成可交互、光标又落在它上面，鼠标移动就归本应用，
    /// 监视器不再触发（`AppDelegate.configureInteraction()`里那段注释写的就是这条）。
    /// 于是帧循环一停（分辨率变更后`CADisplayLink`不再回调），`ignoresMouseEvents`就**永久**停在
    /// 当时那一刻的值上；如果那一刻光标正好在某只气球上，普通层与前方层两张整屏表面
    /// （level 3 与 24，盖在所有普通窗口之上）就一直吃掉全屏的点击，用户看到的是「点哪个应用都点不进去」。
    /// 表面本身是透明的、气球又因为帧循环停了而没画出来，所以用户只会归咎于当时开着的设置窗口。
    ///
    /// 帧循环看门狗与屏幕重配两条路径都调它，把穿透强行恢复成安全值；下一帧
    /// `updateClickThrough`会按真实光标位置重新判定，不会因此少收该收的事件。
    func releaseClickCapture() {
        for s in surfaces where !s.window.ignoresMouseEvents {
            s.window.ignoresMouseEvents = true
        }
    }

    /// 框选矩形（世界坐标，nil表示收起）。
    func showMarquee(_ rect: BoardRect?, displays: DisplayManager) {
        // 框选矩形画在独立的`CAShapeLayer`上（不经`render(_:displays:)`的Metal提交路径），本身
        // 不受"相同帧跳过"影响；这里仍然作废一次缓存（回归修复，决策184排期批二）是为了保险——
        // 万一将来框选反馈并入Metal管线，或者框选期间恰好有别的判据把画面判成"没变"，这一步都不会
        // 漏掉一次强制提交，代价可忽略（顶多多提交一帧）。
        invalidateFrameCache()
        for s in surfaces {
            guard let rect else {
                if !s.marquee.isHidden { s.marquee.isHidden = true }
                continue
            }
            guard s.layer == .normal else { continue }
            let o = s.screenFrame.origin
            let a = displays.toPoints(Vector2(x: rect.minX, y: rect.minY))
            let b = displays.toPoints(Vector2(x: rect.maxX, y: rect.maxY))
            let r = NSRect(x: a.x - o.x, y: a.y - o.y, width: b.x - a.x, height: b.y - a.y)
            s.marquee.path = CGPath(rect: r, transform: nil)
            s.marquee.isHidden = false
        }
    }

    /// 全局光源的几何（纯函数，测试与产品共用）：光源放在允许区域的左上角，半径取区域对角线，
    /// 这样整屏的衰减平缓、更接近平行光。**入参与出参都是米**——着色器的
    /// `falloff = 1/(1+(distance/radius)^2)`在世界坐标里算，传点进来就等于把衰减尺度放大
    /// `pointsPerMeter`倍（那正是决策185 记的那个单位错误）。
    static func globalLight(regionFrame f: BoardRect, intensity: Double)
        -> (position: Vector2, radius: Double, intensity: Double, color: SIMD3<Float>) {
        let diagonal = (f.width * f.width + f.height * f.height).squareRoot()
        return (position: Vector2(x: f.minX, y: f.maxY), radius: diagonal,
                intensity: intensity, color: SIMD3<Float>(1.0, 0.98, 0.94))
    }

    /// 帧边界：按快照把每只气球分派到「所在显示器 × 层级」的表面，交给Metal渲染管线。
    /// 全局光源：屏幕左上角，半径取整屏对角线，使全屏衰减平缓（接近平行光）。
    func globalLight(displays: DisplayManager)
        -> [(position: Vector2, radius: Double, intensity: Double, color: SIMD3<Float>)] {
        guard globalLightEnabled, let first = displays.displays.first else { return [] }
        // 单位修正（决策185 末段的甲案，需求方2026-09-18 定案接受）：用`first.region.frame`（**米**），
        // 不是`first.frame`（点）。着色器的`falloff = 1/(1+(distance/radius)^2)`要的是米，
        // 原来拿点当米，光源位置与半径被夸大`pointsPerMeter`倍（本机1710×1112点、735.7 pt/m：
        // 位置(0, 1112)「米」、半径2039.8「米」，正确值是(0, 1.51)米、半径2.77米），
        // 衰减实质失效、等于一盏均匀光。修正后屏幕远角落（距离等于半径处）的全局光降到一半，
        // 这正是需求方接受的观感变化。
        return [LayerManager.globalLight(regionFrame: first.region.frame, intensity: globalLightIntensity)]
    }

    /// 窗口取色（需求4.2.3.3「窗口参与光照计算」）。矩形换算在**主线程**做完再交给采样器，
    /// 采样器那边的异步段就不必再碰`DisplayManager`。
    private func sampleWindowColours(displays: DisplayManager) {
        guard windowsAsLightSources, let first = displays.displays.first else {
            windowSampler.invalidateSamplingTarget()
            return
        }
        windowSampler.powerLevel = powerLevel
        windowSampler.sampleIfNeeded(displayID: CGDirectDisplayID(first.id), displayFrame: first.frame, windows: windows,
                                     toPoints: { rect in
                                         NSRect(x: displays.toPoints(Vector2(x: rect.minX, y: rect.minY)).x,
                                                y: displays.toPoints(Vector2(x: rect.minX, y: rect.minY)).y,
                                                width: rect.width * displays.pointsPerMeter,
                                                height: rect.height * displays.pointsPerMeter)
                                     },
                                     onColorsChanged: { [weak self] in
                                         guard let self, self.windowsAsLightSources,
                                               self.windowSampler.colors != self.lastRenderedWindowColors else { return }
                                         self.onWindowLightColorsChanged?()
                                     })
    }

    func render(_ snapshot: WorldSnapshot, displays: DisplayManager, requireOffscreen: Bool = true) {
        r141LastRenderSucceeded = false
        nativeDesktopSubmittedSurfaces = 0
        // A visible release render always uses the normal product surfaces,
        // even if a prior diagnostic left a capture target installed.
        if nativeDesktopVisible && !requireOffscreen { r141OffscreenTarget = nil }
        guard let renderer else { return }
        if let (texture, origin, size) = r141OffscreenTarget {
            // Input and marquee follow the exact camera submitted this frame.
            r141PreviewCamera = (origin, size)
            r141SetPreviewMarquee(r141PreviewMarqueeRect)
            r141UpdatePointerCapture()
            // Timer-driven visible frames do not also redraw and synchronously
            // wait for the capture texture. Explicit captures retain the default
            // offscreen path and must render before reading that texture.
            if !requireOffscreen, let window = r141PreviewWindow, window.isVisible,
               let metal = r141PreviewMetal {
                r141LastRenderSucceeded = renderer.render(layer: metal, balloons: snapshot.balloons, windows: [],
                    origin: origin, sizeMeters: size, presentationMetrics: r141PreviewMeter)
                return
            }
            r141LastRenderSucceeded = renderer.render(texture: texture, balloons: snapshot.balloons, windows: [], origin: origin, sizeMeters: size)
            if let window = r141PreviewWindow, window.isVisible, let metal = r141PreviewMetal {
                _ = renderer.render(layer: metal, balloons: snapshot.balloons, windows: [], origin: origin, sizeMeters: size, presentationMetrics: r141PreviewMeter)
            }
            return
        }
        guard !LiquidReleaseBootstrap.isHeadless, nativeDesktopVisible else { return }
        // An unchanged successfully displayed frame and an empty transparent
        // scene are valid no-submit results. A failed draw invalidates below.
        r141LastRenderSucceeded = true
        // 窗口取色必须在「不提交相同帧」的早退**之前**（需求方1.0.0实机第11条后半「开启后看不出效果」）：
        // 世界静止时这一帧逐位相同、早退生效，`sampleIfNeeded`一次也不会被调到，于是`colors`永远空。
        // 而窗口配色恰恰是在气球不动的时候才变（用户在看网页、切标签页），采色跟画面变不变本来就无关。
        // 采色自己带背压与档位闸门（`WindowLightSampler`），放到这里不会提高抓屏频率。
        sampleWindowColours(displays: displays)
        // The sampled colour can change without a geometry or physics update.
        let windowColors = windowsAsLightSources ? windowSampler.colors : [:]
        // 「不提交相同帧」（§4，决策184排期批二）：整帧内容与上一次实际提交的逐位相同就直接返回，
        // 连自愈检查、`surfaceIndex`分派都不做——静止时最常见的一帧，成本要压到最低。
        // 加了一层上限（回归修复）：连续跳过次数到了`maxConsecutiveIdenticalFrameSkips`就不再跳过，
        // 无论内容是否真的相同都强制走一次完整提交——防止某个会改变画面但忘了调
        // `invalidateFrameCache()`的入口，把画面永久卡在旧帧上。
        if let last = lastRenderedBalloons, snapshot.balloons == last,
           snapshot.connections == lastRenderedConnections,
           Self.samePresentedWindows(windows, as: lastRenderedWindows),
           windowColors == lastRenderedWindowColors,
           consecutiveIdenticalFrameSkips < LayerManager.maxConsecutiveIdenticalFrameSkips {
            skippedIdenticalFrameCount += 1
            consecutiveIdenticalFrameSkips += 1
            return
        }
        consecutiveIdenticalFrameSkips = 0
        committedFrameCount += 1
        lastRenderedBalloons = snapshot.balloons
        lastRenderedConnections = snapshot.connections
        lastRenderedWindows = windows
        lastRenderedWindowColors = windowColors
        // 自愈（需求方2026-09-16：关掉「仅在主显示器上运行」后气球全消失、只能重开应用）：
        // 有气球要画却一个表面都没有，说明上一次`rebuild`没建出东西。与其让用户重开应用，
        // 不如当场重建一次；连续失败才报警，避免每帧刷屏。
        if surfaces.isEmpty && !snapshot.balloons.isEmpty {
            rebuild(displays: displays)
            if surfaces.isEmpty {
                r141LastRenderSucceeded = false
                missingSurfaceFrames += 1
                if missingSurfaceFrames == 60 && !reportedMissingSurfaces {
                    reportedMissingSurfaces = true
                    NSLog("BalloonSpace: 有气球却建不出覆盖层表面（显示器选择：mainOnly=\(displays.mainOnly) 屏幕数=\(NSScreen.screens.count)）")
                    onDiagnosticNeeded?("自愈失败：有气球却建不出覆盖层表面（连续60帧）")
                }
                return
            }
            missingSurfaceFrames = 0
        }
        // 表面存在但层没绑设备时同样自愈：没设备的层`nextDrawable()`一律返回nil，画了也看不见（决策98）
        if surfaces.contains(where: { $0.metalLayer.device == nil }) {
            rebuild(displays: displays)
        }
        guard !surfaces.isEmpty else { r141LastRenderSucceeded = false; return }
        let byKey = LayerManager.balloonsBySurface(snapshot.balloons,
                                                   registeredShapes: renderer.registeredShapes) { b in
            let center = displays.toPoints(b.centroid)
            guard let index = surfaceIndex(centerPoints: center, layer: b.layer) else { return nil }
            let surface = surfaces[index]
            return "\(surface.displayID)/\(surface.layer.rawValue)"
        }
        var linesByKey: [String: [BalloonRenderer.ConnectionLine]] = [:]
        // 绳色取两端气球本色、不透明度随各自的用户透明度走（决策150「透明度与气球接近」的口径）；
        // 与窗口的连接另一端没有气球，两端同色、不渐变
        func ropeColor(_ b: BalloonSnapshot) -> SIMD4<Float> {
            SIMD4(Float(b.color.red), Float(b.color.green), Float(b.color.blue),
                  Float(b.color.alpha * BalloonRenderer.connectionAlphaScale))
        }
        for c in snapshot.connections where c.isActive {
            guard let a = snapshot.balloons.first(where: { $0.id == c.balloonA }) else { continue }
            let center = displays.toPoints(a.centroid)
            guard let index = surfaceIndex(centerPoints: center, layer: a.layer) else { continue }
            let surface = surfaces[index]
            let pa = Vector2(x: Double(c.endpointA.x), y: Double(c.endpointA.y))
            let pb = Vector2(x: Double(c.endpointB.x), y: Double(c.endpointB.y))
            // 珠子链的中间点（决策150）；快照没带就退回直线
            let middle = c.points.map { Vector2(x: Double($0.x), y: Double($0.y)) }
            let colorA = ropeColor(a)
            let colorB = c.balloonB.flatMap { id in snapshot.balloons.first { $0.id == id } }.map(ropeColor) ?? colorA
            let line = BalloonRenderer.ConnectionLine(points: [pa] + middle + [pb], colorA: colorA, colorB: colorB)
            // 绳子跟着端点A的当前表面走，每帧只绘制一次。
            let key = "\(surface.displayID)/\(surface.layer.rawValue)"
            linesByKey[key, default: []].append(line)
        }
        // 连接线半宽取1.5 pt
        let halfWidth = displays.metersFromPoints(1.5)
        // 全局光**永远**在（需求方2026-09-16定的那一盏：屏幕左上角、半径取对角线，整屏衰减平缓、
        // 更接近平行光）；窗口光（需求4.2.3.3，低分辨率抓屏取各窗口平均色）是**叠加**上去的，不是替换。
        // 改前是二选一，于是「开启窗口参与光照」在采不到颜色时（没权限、刚开启还没采到第一张）
        // 连全局光一起关掉，屏幕只会更暗——正是需求方说的「开启后看不出效果」。
        // 抓屏本身在`render`开头的`sampleWindowColours`里做（必须在「不提交相同帧」早退之前）。
        var extra = globalLight(displays: displays)
        if windowsAsLightSources {
            extra += windowSampler.lights(for: windows, intensity: 0.8, sampledColors: windowColors)
        }
        renderer.extraLights = extra
        // 窗口光照：气球颜色透射到窗口边缘，只画在前方层（在窗口之上，且点击穿透）
        var glowsByKey: [String: [(a: Vector2, b: Vector2, halfWidth: Double, color: SIMD4<Float>)]] = [:]
        if windowLighting, !windows.isEmpty {
            let reach = displays.metersFromPoints(120)
            let glows = WindowEdgeLighting.glows(balloons: snapshot.balloons, windows: windows, reach: reach)
            for glow in glows {
                let center = displays.toPoints(Vector2(x: (glow.a.x + glow.b.x) / 2, y: (glow.a.y + glow.b.y) / 2))
                guard let index = surfaceIndex(centerPoints: center, layer: .front) else { continue }
                glowsByKey["\(surfaces[index].displayID)/front", default: []].append(glow)
            }
        }
        // 原子换层的另一半：这一帧拿到球的表面排在交出球的表面之前提交（见`surfaceCommitOrder`）。
        let surfaceKeys = surfaces.map { "\($0.displayID)/\($0.layer.rawValue)" }
        let assignmentNow = byKey.mapValues { $0.map { $0.id } }
        let order = LayerManager.surfaceCommitOrder(keys: surfaceKeys, previous: lastFrameAssignment, current: assignmentNow)
        var waitingForSurface = Set<BalloonID>()
        for index in order {
            let s = surfaces[index]
            let key = surfaceKeys[index]
            let list = byKey[key] ?? []
            let lines = linesByKey[key] ?? []
            let glows = glowsByKey[key] ?? []
            // 本帧与上帧都空时不提交（整屏透明层的提交也要花电）
            if list.isEmpty && lines.isEmpty && glows.isEmpty && !s.hadContent { continue }
            if !waitingForSurface.isEmpty,
               (lastFrameAssignment[key] ?? []).contains(where: { waitingForSurface.contains($0) && !(assignmentNow[key] ?? []).contains($0) }) {
                waitingForSurface.formUnion(assignmentNow[key] ?? [])
                continue
            }
            let world = displays.toWorld(s.screenFrame)
            let drew = renderer.render(layer: s.metalLayer, balloons: list, windows: windows,
                                       origin: Vector2(x: world.minX, y: world.minY),
                                       sizeMeters: Vector2(x: world.width, y: world.height),
                                       connections: lines, connectionHalfWidth: halfWidth, glows: glows,
                                       presentationMetrics: s.presentationMetrics)
            nativeDesktopSubmittedSurfaces += 1
            r141LastRenderSucceeded = r141LastRenderSucceeded && drew
            // 有东西要画却一直画不出来时出声：`nextDrawable()`返回nil这类问题本身没有任何可见反馈，
            // 屏幕上只是一片空（决策98）。只报一次，避免刷屏。
            if !list.isEmpty && !drew {
                consecutiveEmptyDraws += 1
                if consecutiveEmptyDraws == 120 && !reportedDrawFailure {
                    reportedDrawFailure = true
                    NSLog("BalloonSpace: 连续120帧有气球要画却没画出来（检查CAMetalLayer的device与drawableSize）")
                    onDiagnosticNeeded?("连续120帧有气球要画却没画出来")
                }
            } else if drew {
                consecutiveEmptyDraws = 0
            }
            guard drew else {
                waitingForSurface.formUnion(assignmentNow[key] ?? [])
                continue
            }
            lastFrameAssignment[key] = assignmentNow[key]
            surfaces[index].hadContent = !list.isEmpty || !lines.isEmpty || !glows.isEmpty
        }
        lastCommitOrder = order.map { surfaceKeys[$0] }
        // Do not let the normal identical-frame cache hide a failed submission.
        if !r141LastRenderSucceeded { invalidateFrameCache() }
    }
}
