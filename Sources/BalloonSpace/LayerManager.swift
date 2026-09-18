import AppKit
import QuartzCore
import BalloonCore

/// 层级管理（P3核心 / P6双层迁移）：每块显示器三张透明穿透表面（后方：桌面层之上；窗口层：浮动层；前方：状态栏之下），
/// 每张表面持有一个`CAMetalLayer`（渲染管线由模块开发agent接入）；按快照里每只气球的`layer`决定它画在哪张表面（归属切换在帧边界完成）。
/// 渲染由`BalloonRenderer`（Metal）负责。CoreGraphics占位绘制已随Metal管线接入归档到`__deprecated/`。
final class LayerManager {
    private final class OverlayWindow: NSWindow {
        override var canBecomeKey: Bool { false }
        override var canBecomeMain: Bool { false }
    }

    /// 覆盖窗口上的交互视图（P4）：只在光标落在气球上时才收到事件（窗口的`ignoresMouseEvents`由`updateClickThrough`开关）。
    final class InteractiveView: NSView {
        weak var manager: LayerManager?
        override var isFlipped: Bool { false }
        override func mouseDown(with event: NSEvent) {
            manager?.router?.mouseDown(at: NSEvent.mouseLocation, modifiers: event.modifierFlags, rightButton: false)
        }
        override func mouseDragged(with event: NSEvent) {
            manager?.router?.mouseDragged(to: NSEvent.mouseLocation, modifiers: event.modifierFlags)
        }
        override func mouseUp(with event: NSEvent) {
            manager?.router?.mouseUp(at: NSEvent.mouseLocation, modifiers: event.modifierFlags)
        }
        override func rightMouseDown(with event: NSEvent) {
            manager?.router?.mouseDown(at: NSEvent.mouseLocation, modifiers: event.modifierFlags, rightButton: true)
        }
        override func rightMouseDragged(with event: NSEvent) {
            manager?.router?.mouseDragged(to: NSEvent.mouseLocation, modifiers: event.modifierFlags)
        }
        override func rightMouseUp(with event: NSEvent) {
            manager?.router?.mouseUp(at: NSEvent.mouseLocation, modifiers: event.modifierFlags)
        }
    }

    private struct Surface: SurfaceProbeLike {
        var window: OverlayWindow
        var metalLayer: CAMetalLayer
        var marquee: CAShapeLayer
        var screenFrame: NSRect
        var displayID: Int
        var layer: BalloonLayer
        /// 上一帧画过东西（空了要再清一次，之后就不必每帧提交）。
        var hadContent = false

        var probeLayer: BalloonLayer { layer }
        var probeScreenFrame: NSRect { screenFrame }
    }

    private var surfaces: [Surface] = []
    /// 「不提交相同帧」（§4，决策184排期批二）：与上一次实际提交的内容逐位比较，相同则整帧跳过
    /// （连`nextDrawable`都不取，静止时GPU完全不工作）。只比较`render(_:displays:)`真正读取的
    /// 三样东西——`WorldSnapshot.balloons`/`connections`都是`Equatable`（顶点/颜色/层级/λ等全字段
    /// 参与比较），`windows`（`WindowObstacle`）同样`Equatable`；`tick`/`simTime`故意不参与比较——
    /// §3「静止时降频」为了绕开子步数暴涨会让世界内部时钟继续走，这两个字段因此逐帧变化，
    /// 但视觉上什么都没变过。`nil`表示"还没提交过第一帧"，这时必须走一次完整路径。
    private var lastRenderedBalloons: [BalloonSnapshot]?
    private var lastRenderedConnections: [ConnectionSnapshot] = []
    private var lastRenderedWindows: [WindowObstacle] = []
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
    private(set) var renderer = BalloonRenderer()
    /// 窗口作为光源与窗口边缘光照的开关（需求4.2.3.3，由设置注入）。
    /// 全局光源（未开启窗口取色时的默认照明，需求方2026-09-16）：屏幕左上角。
    /// 这几个都带`didSet`调`invalidateFrameCache()`（回归修复，决策184排期批二）：它们改变画面，
    /// 但不在`render(_:displays:)`"相同帧跳过"比较的三个输入（`balloons`/`connections`/`windows`）
    /// 里，不invalidate的话在世界静止期间改光照/EDR开关，画面会卡在改之前的样子直到气球再动。
    var globalLightEnabled = true { didSet { invalidateFrameCache() } }
    var globalLightIntensity = 0.9 { didSet { invalidateFrameCache() } }
    var windowsAsLightSources = false { didSet { invalidateFrameCache() } }
    var windowLighting = false { didSet { invalidateFrameCache() } }
    /// EDR高光开关（需求方2026-09-16排队，决策184渲染侧待办）：默认关。由`AppDelegate`按
    /// `AppSettings.edrHighlightsEnabled`注入（与`windowLighting`同一模式），`rebuild(displays:)`
    /// 建表面时读这个值决定`CAMetalLayer.pixelFormat`。**显示侧未经实机验证**：
    /// 非HDR屏与桌面合成窗口下的实际表现要等需求方解锁设备后复测，今晚没有屏幕可看。
    var edrHighlightsEnabled = false { didSet { invalidateFrameCache() } }
    private let windowSampler = WindowLightSampler()
    private var consecutiveEmptyDraws = 0
    private var missingSurfaceFrames = 0
    private var reportedMissingSurfaces = false
    private var reportedDrawFailure = false
    /// 本帧的窗口障碍物（渲染阶段的窗口矩形外投影要用，指引3.2第12条）。
    var windows: [WindowObstacle] = []
    /// 交互分发（P4）。
    weak var router: InputRouter?
    /// 渲染层自己发现「画不出来」时请上层抓一份显示器状态快照并落盘（决策137的后续）。
    /// 渲染层看不到设置与世界快照，所以只报原因，由`AppDelegate`组装。
    var onDiagnosticNeeded: ((String) -> Void)?
    /// 每层的窗口级别：后方在桌面之上，窗口层在普通窗口之上（浮动），前方在浮动面板之上、菜单栏之下。
    static func windowLevel(for layer: BalloonLayer) -> NSWindow.Level {
        switch layer {
        case .behind: return NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopWindow)) + 1)
        case .normal: return .floating
        case .front: return NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.statusWindow)) - 1)
        }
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
        metal.pixelFormat = pixelFormat
        metal.framebufferOnly = true
        metal.contentsScale = scale
        metal.drawableSize = CGSize(width: bounds.width * scale, height: bounds.height * scale)
        if pixelFormat == .rgba16Float {
            // 以下几行只能设、不能验（机器锁屏/显示器休眠，今晚没有屏幕可看；决策184EDR渲染侧待办）：
            // `wantsExtendedDynamicRangeContent`是否真的在透明覆盖窗口合成到桌面时保留了头空间、
            // 非HDR屏幕上是钳回1.0还是整体变暗，都要等需求方解锁设备后用真机复测。
            metal.wantsExtendedDynamicRangeContent = true
            if let space = CGColorSpace(name: CGColorSpace.extendedLinearSRGB) {
                metal.colorspace = space
            }
            // HDR10静态元数据：峰值亮度是猜的保守值（消费级HDR显示器常见的一档），
            // 不是从这块屏实测出来的——真实设备上的观感要等解锁后再核实与调整。
            metal.edrMetadata = CAEDRMetadata.hdr10(minLuminance: 0, maxLuminance: 400, opticalOutputScale: 100)
        }
        return metal
    }

    /// 供渲染管线取用的Metal层（每显示器每层一个）。
    func metalLayer(displayID: Int, layer: BalloonLayer) -> CAMetalLayer? {
        surfaces.first { $0.displayID == displayID && $0.layer == layer }?.metalLayer
    }

    /// 「中止」与「重启渲染」（需求4.1.4.1）：销毁全部覆盖表面与Metal资源。
    /// 断屏时也走这条（§4「显示器断开时释放该屏的表面」，`AppDelegate.screensChanged()`）。
    func teardown() {
        surfaces.forEach { $0.window.orderOut(nil) }
        surfaces.removeAll()
        // 新表面重建后第一帧必须整个走完（哪怕内容与断屏前逐位相同），否则新层还没画过
        // 任何东西就被「相同帧跳过」拦住，屏幕上会一直是空的。
        invalidateFrameCache()
    }

    func rebuild(displays: DisplayManager) {
        surfaces.forEach { $0.window.orderOut(nil) }
        surfaces.removeAll()
        for screen in displays.selectedScreens {
            let id = Int(displays.displayID(of: screen))
            for layer in BalloonLayer.allCases {
                surfaces.append(makeSurface(screen: screen, displayID: id, layer: layer))
            }
        }
        // 理由同`teardown()`：新表面是空的，不能被「相同帧跳过」拦住第一帧。
        invalidateFrameCache()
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
        for s in surfaces {
            if hidden { s.window.orderOut(nil) } else { s.window.orderFrontRegardless() }
        }
    }

    private func makeSurface(screen: NSScreen, displayID: Int, layer: BalloonLayer) -> Surface {
        let window = OverlayWindow(contentRect: screen.frame, styleMask: [.borderless], backing: .buffered, defer: false, screen: screen)
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        window.ignoresMouseEvents = true
        // Q34：跨所有桌面Space同一批气球；不带.fullScreenAuxiliary，原生全屏Space内不显示气球
        window.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        window.level = LayerManager.windowLevel(for: layer)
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
        window.orderFrontRegardless()
        metal.drawableSize = CGSize(width: view.bounds.width * screen.backingScaleFactor,
                                    height: view.bounds.height * screen.backingScaleFactor)
        return Surface(window: window, metalLayer: metal, marquee: marquee, screenFrame: screen.frame, displayID: displayID, layer: layer)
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
    /// - 前层／普通层的球不受影响（它们本来就画在窗口之上，点它们天经地义）；
    /// - 同一点若前层也有球，`topmost`先返回前层那只，以球为准（需求方口径「同一点前层有球以球为准」）；
    /// - 手势进行中／右键菜单开着／「连接」拾取模式一律照收（`capturesRegardlessOfHit`），
    ///   否则一个已经开始的拖动会在球跑到窗口后面的那一刻丢掉后续事件。
    /// - 窗口表为空（还没拿到第一份采样、或全被设置过滤掉了）时不否决任何东西，
    ///   等于回到改前行为：宁可偶尔多收一次事件，也不要在「其实没有窗口挡着」时点不到球。
    ///
    /// 纯值、可离屏单测（`ClickThroughLayerTests`）：输入是表面探针数组、光标的屏幕点与世界点、
    /// 命中层级、普通层窗口表（世界坐标，米），输出是每张表面新的`ignoresMouseEvents`。
    static func clickThroughFlags(surfaces: [SurfaceProbeLike],
                                  screenPoint: NSPoint,
                                  worldPoint: Vector2,
                                  hitLayer: BalloonLayer?,
                                  windows: [WindowObstacle],
                                  capturesRegardlessOfHit: Bool) -> [Bool] {
        var capture = capturesRegardlessOfHit || hitLayer != nil
        if !capturesRegardlessOfHit, hitLayer == .behind {
            // 只有普通层窗口才挡得住后方层的球（`WindowObstacle.layer`就是"这个窗口阻挡哪一层"）。
            let covered = windows.contains { $0.layer == .normal && $0.frame.contains(worldPoint) }
            if covered { capture = false }
        }
        return surfaces.map { s in
            let interactive = capture && s.probeLayer != .behind && s.probeScreenFrame.contains(screenPoint)
            return !interactive
        }
    }

    /// 点击穿透（P4）：光标落在气球上（或手势进行中）时才让覆盖窗口收事件，其余时刻完全穿透，
    /// 「不在气球上」的拖动照常走系统原生动作（需求4.1.1）。只对普通层与前方层开；后方层在窗口之下，不接受交互。
    /// 分层判据见`clickThroughFlags`。
    func updateClickThrough(at screenPoint: NSPoint) {
        guard let router else { return }
        let flags = LayerManager.clickThroughFlags(surfaces: surfaces,
                                                   screenPoint: screenPoint,
                                                   worldPoint: router.toWorld(screenPoint),
                                                   hitLayer: router.balloonLayer(at: screenPoint),
                                                   windows: windows,
                                                   capturesRegardlessOfHit: router.capturesRegardlessOfHit)
        for (s, ignores) in zip(surfaces, flags) {
            if s.window.ignoresMouseEvents != ignores { s.window.ignoresMouseEvents = ignores }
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

    /// 帧边界：按快照把每只气球分派到「所在显示器 × 层级」的表面，交给Metal渲染管线。
    /// 全局光源：屏幕左上角，半径取整屏对角线，使全屏衰减平缓（接近平行光）。
    private func globalLight(displays: DisplayManager)
        -> [(position: Vector2, radius: Double, intensity: Double, color: SIMD3<Float>)] {
        guard globalLightEnabled, let first = displays.displays.first else { return [] }
        // **已知的单位错误，故意保留（决策185）**：`first.frame`是点、这里当米用，而着色器的
        // `falloff = 1/(1+(distance/radius)^2)`要的是米。光源位置与半径因此被夸大约736倍
        // （本机1710×1112点、735.7 pt/m：半径2039.8「米」对应正确值2.77米），衰减实质失效、等于均匀光。
        // 2026-09-17夜间已查明并写出修正（改用`first.region.frame`，米制），但修正会让远角落的全局光
        // 降到一半、改变需求方已验收的光照观感；他不在场，编排者决定不替他改，两条路摆在指引决策185里等他定。
        let f = first.frame
        let diagonal = (f.width * f.width + f.height * f.height).squareRoot()
        return [(position: Vector2(x: f.minX, y: f.maxY), radius: diagonal,
                 intensity: globalLightIntensity, color: SIMD3<Float>(1.0, 0.98, 0.94))]
    }

    func render(_ snapshot: WorldSnapshot, displays: DisplayManager) {
        guard let renderer else { return }
        // 「不提交相同帧」（§4，决策184排期批二）：整帧内容与上一次实际提交的逐位相同就直接返回，
        // 连自愈检查、`surfaceIndex`分派都不做——静止时最常见的一帧，成本要压到最低。
        // 加了一层上限（回归修复）：连续跳过次数到了`maxConsecutiveIdenticalFrameSkips`就不再跳过，
        // 无论内容是否真的相同都强制走一次完整提交——防止某个会改变画面但忘了调
        // `invalidateFrameCache()`的入口，把画面永久卡在旧帧上。
        if let last = lastRenderedBalloons, snapshot.balloons == last,
           snapshot.connections == lastRenderedConnections, windows == lastRenderedWindows,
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
        // 自愈（需求方2026-09-16：关掉「仅在主显示器上运行」后气球全消失、只能重开应用）：
        // 有气球要画却一个表面都没有，说明上一次`rebuild`没建出东西。与其让用户重开应用，
        // 不如当场重建一次；连续失败才报警，避免每帧刷屏。
        if surfaces.isEmpty && !snapshot.balloons.isEmpty {
            rebuild(displays: displays)
            if surfaces.isEmpty {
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
        let registered = renderer.registeredShapes
        var byKey: [String: [BalloonSnapshot]] = [:]
        for b in snapshot.balloons where registered.contains(b.shape.rawValue) {
            let center = displays.toPoints(b.centroid)
            guard let index = surfaceIndex(centerPoints: center, layer: b.layer) else { continue }
            let surface = surfaces[index]
            byKey["\(surface.displayID)/\(surface.layer.rawValue)", default: []].append(b)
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
            linesByKey["\(surface.displayID)/\(surface.layer.rawValue)", default: []]
                .append(BalloonRenderer.ConnectionLine(points: [pa] + middle + [pb], colorA: colorA, colorB: colorB))
        }
        // 连接线半宽取1.5 pt
        let halfWidth = displays.metersFromPoints(1.5)
        // 窗口作为光源（需求4.2.3.3的高级功能）：低分辨率抓屏取各窗口平均色，2 Hz更新
        if windowsAsLightSources, let first = displays.displays.first {
            windowSampler.sampleIfNeeded(displayID: CGDirectDisplayID(first.id), windows: windows,
                                         toPoints: { [displays] rect in
                                             NSRect(x: displays.toPoints(Vector2(x: rect.minX, y: rect.minY)).x,
                                                    y: displays.toPoints(Vector2(x: rect.minX, y: rect.minY)).y,
                                                    width: rect.width * displays.pointsPerMeter,
                                                    height: rect.height * displays.pointsPerMeter)
                                         })
            renderer.extraLights = windowSampler.lights(for: windows, intensity: 0.8)
        } else {
            // 未开启窗口取色时给一个全局光源（需求方2026-09-16）：置于屏幕左上角，半径取对角线，
            // 这样整屏的衰减平缓、更接近平行光，气球朝左上的一侧受光。
            renderer.extraLights = globalLight(displays: displays)
        }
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
        for (index, s) in surfaces.enumerated() {
            let key = "\(s.displayID)/\(s.layer.rawValue)"
            let list = byKey[key] ?? []
            let lines = linesByKey[key] ?? []
            let glows = glowsByKey[key] ?? []
            // 本帧与上帧都空时不提交（整屏透明层的提交也要花电）
            if list.isEmpty && lines.isEmpty && glows.isEmpty && !s.hadContent { continue }
            let world = displays.toWorld(s.screenFrame)
            let drew = renderer.render(layer: s.metalLayer, balloons: list, windows: windows,
                                       origin: Vector2(x: world.minX, y: world.minY),
                                       sizeMeters: Vector2(x: world.width, y: world.height),
                                       connections: lines, connectionHalfWidth: halfWidth, glows: glows)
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
            surfaces[index].hadContent = !list.isEmpty || !lines.isEmpty || !glows.isEmpty
        }
    }
}
