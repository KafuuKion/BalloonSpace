import AppKit
import Metal
import QuartzCore
import BalloonCore

/// 显示器与覆盖层的状态快照（决策137的后续：让「关掉『仅在主显示器上运行』后气球全消失」下一次发生时一定能抓到）。
///
/// 设计要点：
/// 1. **全部做成纯值类型**。一份快照里不含任何`NSScreen`、`NSWindow`、`CAMetalLayer`引用，
///    所以测试可以离屏构造任意多屏布局（两屏左右、上下、分辨率不同、主屏在右的负坐标……）
///    并对同一套判据跑分析，不需要真实硬件。
/// 2. **归属判定用的是产品代码本身**。`DisplayManager.select`与`DisplayDiagnostics.surfaceIndex`
///    既被`refresh`／`LayerManager.render`调用，也被分析与测试调用，不存在「测试里另写一份」的偏差。
/// 3. **落地成文件**。只有一条`NSLog`时需求方要去Console里翻，实际上从来没抓到过；
///    改成写`~/Library/Logs/BalloonSpace/display-state-<时间>.log`，把文件发过来就够。

// MARK: - 探针（纯值类型）

/// 一块显示器的可观测量（点坐标，AppKit全局系：主屏左下为原点、y向上）。
struct ScreenProbe: Equatable {
    var displayID: Int
    var frame: NSRect
    var visibleFrame: NSRect
    var backingScaleFactor: Double
    /// 物理宽度（毫米，`CGDisplayScreenSize`）；0表示无EDID。
    var physicalWidthMillimeters: Double
    /// 这块屏是不是镜像组的一员（`CGDisplayIsInMirrorSet`，轨八新增）。
    ///
    /// 需求方第21条的原话是「接入或断开**镜像**的外接显示器」，而镜像时 `NSScreen.screens`
    /// 可能只剩一块、两块屏也可能共用一个 `displayID`（`DisplayManager.refresh` 里那段去重就是
    /// 为它写的）。2026-09-18 那一次的四份快照里只有一块屏、一个 id，**看不出**它到底是不是
    /// 镜像态——记下这一位，下一次不必再猜。离屏构造的探针默认 false。
    var isInMirrorSet: Bool

    /// AppKit里主显示器的frame原点恒为(0,0)，`DisplayManager.refresh`就是按这个找主屏的。
    var isMain: Bool { frame.origin == .zero }

    init(displayID: Int, frame: NSRect, visibleFrame: NSRect? = nil,
         backingScaleFactor: Double = 2, physicalWidthMillimeters: Double = 0,
         isInMirrorSet: Bool = false) {
        self.displayID = displayID
        self.frame = frame
        self.visibleFrame = visibleFrame ?? frame
        self.backingScaleFactor = backingScaleFactor
        self.physicalWidthMillimeters = physicalWidthMillimeters
        self.isInMirrorSet = isInMirrorSet
    }
}

/// 一张覆盖表面（一块显示器 × 一个层级）的可观测量。
struct SurfaceProbe: Equatable {
    var displayID: Int
    var layer: BalloonLayer
    /// 建表面时记下的屏幕矩形（`LayerManager.Surface.screenFrame`，气球归属就按它判定）。
    var screenFrame: NSRect
    /// 覆盖窗口**当前实际所在**的矩形。与`screenFrame`不一致就说明窗口没盖在它该盖的屏幕上。
    var windowFrame: NSRect
    var windowIsVisible: Bool
    var windowLevel: Int
    var ignoresMouseEvents: Bool
    /// `CAMetalLayer.device`是否非nil（nil时`nextDrawable()`一律返回nil，画了也看不见，决策98）。
    var hasMetalDevice: Bool
    var metalDeviceName: String
    var drawableSize: CGSize
    var metalLayerFrame: NSRect
    var contentsScale: Double
    var hadContent: Bool

    init(displayID: Int, layer: BalloonLayer, screenFrame: NSRect, windowFrame: NSRect? = nil,
         windowIsVisible: Bool = true, windowLevel: Int = 0, ignoresMouseEvents: Bool = true,
         hasMetalDevice: Bool = true, metalDeviceName: String = "(离屏构造)",
         drawableSize: CGSize? = nil, metalLayerFrame: NSRect? = nil,
         contentsScale: Double = 2, hadContent: Bool = false) {
        self.displayID = displayID
        self.layer = layer
        self.screenFrame = screenFrame
        self.windowFrame = windowFrame ?? screenFrame
        self.windowIsVisible = windowIsVisible
        self.windowLevel = windowLevel
        self.ignoresMouseEvents = ignoresMouseEvents
        self.hasMetalDevice = hasMetalDevice
        self.metalDeviceName = metalDeviceName
        self.drawableSize = drawableSize
            ?? CGSize(width: screenFrame.width * contentsScale, height: screenFrame.height * contentsScale)
        self.metalLayerFrame = metalLayerFrame ?? NSRect(origin: .zero, size: screenFrame.size)
        self.contentsScale = contentsScale
        self.hadContent = hadContent
    }
}

/// 一只气球在诊断里需要的量。
struct BalloonProbe: Equatable {
    var id: Int
    var shape: String
    var layer: BalloonLayer
    var centroidWorld: Vector2
    var centroidPoints: NSPoint
    var boxWorld: BoardRect
    var fillRatio: Double
}

/// 一份完整快照。
struct DisplayStateSnapshot {
    var capturedAt = Date()
    /// 触发这次抓取的原因（启动、屏幕参数变化、设置变化、自愈失败、`balloonctl displays`……）。
    var reason: String = "手动"
    var appVersion: String = ""
    var buildRevision: String = ""

    var screens: [ScreenProbe] = []
    /// `DisplayManager`当前的选择结果（`displays`数组）。
    var selectedDisplayIDs: [Int] = []
    var regions: [DisplayRegion] = []
    var surfaces: [SurfaceProbe] = []
    var balloons: [BalloonProbe] = []

    // DisplayManager的换算量
    var pointsPerMeter: Double = 0
    var displayScale: Double = 0
    var usedFallbackScale = false

    // 设置
    var mainDisplayOnly = true
    var multiDisplayMode: BoundaryMode = .hard
    var configuredSelectedDisplayIDs: [Int] = []
    /// 世界实际在用的边界模式（`PhysicsSettings.boundaryMode`）。与`multiDisplayMode`不一致本身就是缺陷。
    var boundaryMode: BoundaryMode = .hard
    var defaultBalloonSizePercent: Double = 0
    /// 按当前设置**应当**是多少显示比例（`AppDelegate.applyDisplayScale`的算法），用来抓「启动时没调用它」这类漂移。
    var expectedDisplayScale: Double?

    var renderingSuspended = false
    var isPaused = false
    var rendererHasDevice = true
    var registeredShapes: [String] = []
    var trackedWindowCount = 0

    // MARK: 帧循环（轨八新增，需求方2026-09-18 第21条）
    //
    // 第21条查到最后，「渲染不可见」与「点击被挡住」两条症状的真因都是**帧循环停了**
    // （`CADisplayLink`绑在被拔掉的那块屏上），而当时这份快照里**一个字段都看不出来**：
    // 表面齐全、设备齐全、区域正确，全是绿的。判断只能靠"持续成立的致命项却再没有一份自检快照
    // 落盘"这种间接推理。下面三个字段就是为了让下一次一眼可见。

    /// 当前节能档位（`>= frozen`时`CADisplayLink`本来就是暂停的，不算异常）。
    var powerLevel: PowerLevel = .full
    /// App报告的2.x后端实际发布状态；nil表示该快照没有采集此信息。
    var world2Authority: String?
    /// App报告的最近一次2.x失败原因，保留原文供诊断。
    var world2Failure: String?
    /// 距上一次`frameTick`回调过去了多少秒。`nil`＝没有测量（离屏构造的快照）。
    var secondsSinceLastFrameTick: Double?
    /// `CADisplayLink`对象是否还在，以及它的`isPaused`。
    var hasDisplayLink = true
    var displayLinkPaused = false
    /// 看门狗到目前为止重建过几次link。
    var frameLoopStallCount = 0
}

// MARK: - 异常判据

struct DisplayAnomaly: Equatable {
    enum Severity: String { case fatal = "致命", warning = "可疑" }
    var severity: Severity
    /// 机器可读的短代码，测试按它断言。
    var code: String
    var detail: String
}

enum DisplayDiagnostics {

    /// 「小到看不见」的门限（点）。见`analyze`里`balloonTooSmallToSee`那一条。
    static let minVisibleBalloonPoints = 4.0

    // MARK: 归属判定（产品代码与测试共用同一份）

    /// 气球画在哪张表面上：先找「同层级且屏幕矩形包含质心」的，找不到退回**距离最近**的同层级表面。
    ///
    /// 「退回第一张」是一处已复现的缺陷（离屏矩阵：`wideArea`模式下两屏高度不一致或对角相邻时必然发生）。
    /// 每张表面的渲染原点是它自己那块屏幕的，所以退回到别块屏幕的表面等于把气球画到那块屏幕的可见区域之外，
    /// 屏幕上的表现就是「气球整只没了」，而且没有任何日志能看出来：`nextDrawable`正常、`drew`是true、
    /// GPU占用也正常。退回到**最近**的那张之后，落在两屏之间死区里的气球至少还画在它该出现的那块屏幕上、
    /// 被屏幕边缘裁掉一部分，与算法设计5.6「广域模式屏外顶点不绘制」的口径一致。
    ///
    /// `usedFallback`仍然返回，诊断据此报异常（`wideArea`按可疑、其余模式按致命）。
    static func surfaceIndex(centerPoints: NSPoint, layer: BalloonLayer,
                            surfaces: [SurfaceProbeLike]) -> (index: Int?, usedFallback: Bool) {
        for (i, s) in surfaces.enumerated() where s.probeLayer == layer && s.probeScreenFrame.contains(centerPoints) {
            return (i, false)
        }
        var best: Int?
        var bestDistance = Double.infinity
        for (i, s) in surfaces.enumerated() where s.probeLayer == layer {
            let r = s.probeScreenFrame
            let dx = max(Double(r.minX - centerPoints.x), 0, Double(centerPoints.x - r.maxX))
            let dy = max(Double(r.minY - centerPoints.y), 0, Double(centerPoints.y - r.maxY))
            let d = dx * dx + dy * dy
            if d < bestDistance { bestDistance = d; best = i }
        }
        return (best, best != nil)
    }

    /// 允许区域的「死区」面积：外接矩形减去各屏矩形之和（矩形互不重叠时即为并集之外的部分）。
    /// 出生位置`PhysicsWorld.spawnPosition`是在**外接矩形**上随机的，死区里的点不属于任何显示器。
    static func deadZoneArea(regions: [DisplayRegion]) -> Double {
        guard let first = regions.first else { return 0 }
        var minX = first.frame.minX, maxX = first.frame.maxX
        var minY = first.frame.minY, maxY = first.frame.maxY
        for r in regions.dropFirst() {
            minX = min(minX, r.frame.minX); maxX = max(maxX, r.frame.maxX)
            minY = min(minY, r.frame.minY); maxY = max(maxY, r.frame.maxY)
        }
        let boundsArea = (maxX - minX) * (maxY - minY)
        let sum = regions.reduce(0.0) { $0 + $1.frame.width * $1.frame.height }
        return max(boundsArea - sum, 0)
    }

    // MARK: 分析

    static func analyze(_ s: DisplayStateSnapshot) -> [DisplayAnomaly] {
        var out: [DisplayAnomaly] = []
        func fatal(_ code: String, _ detail: String) { out.append(DisplayAnomaly(severity: .fatal, code: code, detail: detail)) }
        func warn(_ code: String, _ detail: String) { out.append(DisplayAnomaly(severity: .warning, code: code, detail: detail)) }

        if let authority = s.world2Authority {
            if authority == "stalled" {
                fatal("world2AuthorityStalled", "2.x权威后端已停摆")
            } else if authority == "not-published" {
                warn("world2SnapshotNotPublished", "2.x尚未发布合法快照")
            }
        }
        if let failure = s.world2Failure, !failure.isEmpty {
            fatal("world2Failure", "2.x后端失败：\(failure)")
        }

        // 1. 表面本身
        if !s.balloons.isEmpty && s.surfaces.isEmpty && !s.renderingSuspended {
            fatal("noSurfaces", "有\(s.balloons.count)只气球却一张覆盖表面都没有")
        }
        let expectedSurfaces = s.selectedDisplayIDs.count * BalloonLayer.allCases.count
        if !s.surfaces.isEmpty && s.surfaces.count != expectedSurfaces {
            fatal("surfaceCountMismatch",
                  "表面数\(s.surfaces.count)对不上「参与显示器数\(s.selectedDisplayIDs.count)×层级数\(BalloonLayer.allCases.count)=\(expectedSurfaces)」")
        }
        for surface in s.surfaces {
            let tag = "显示器\(surface.displayID)／\(surface.layer.rawValue)"
            if !surface.hasMetalDevice { fatal("layerWithoutDevice", "\(tag)的CAMetalLayer没绑设备（nextDrawable恒为nil，决策98）") }
            if surface.drawableSize.width < 1 || surface.drawableSize.height < 1 {
                fatal("zeroDrawableSize", "\(tag)的drawableSize是\(fmt(surface.drawableSize))")
            }
            if !surface.windowIsVisible { fatal("surfaceWindowHidden", "\(tag)的覆盖窗口不可见") }
            if !rectsAlmostEqual(surface.windowFrame, surface.screenFrame) {
                fatal("surfaceWindowOffScreen",
                      "\(tag)的覆盖窗口在\(fmt(surface.windowFrame))，而它该盖的屏幕是\(fmt(surface.screenFrame))")
            }
            if !s.screens.contains(where: { $0.displayID == surface.displayID }) {
                fatal("surfaceForUnknownScreen", "\(tag)对应的显示器已经不在`NSScreen.screens`里")
            }
            let expectedDrawable = CGSize(width: surface.screenFrame.width * surface.contentsScale,
                                          height: surface.screenFrame.height * surface.contentsScale)
            if abs(surface.drawableSize.width - expectedDrawable.width) > 1
                || abs(surface.drawableSize.height - expectedDrawable.height) > 1 {
                warn("drawableSizeMismatch",
                     "\(tag)的drawableSize\(fmt(surface.drawableSize))对不上「屏幕\(fmt(surface.screenFrame.size))×\(surface.contentsScale)」")
            }
        }
        for id in s.selectedDisplayIDs {
            let count = s.surfaces.filter { $0.displayID == id }.count
            if !s.surfaces.isEmpty && count != BalloonLayer.allCases.count {
                fatal("missingLayerForScreen", "显示器\(id)只有\(count)张表面，应当是\(BalloonLayer.allCases.count)张")
            }
        }

        // 2. 换算与区域
        if s.pointsPerMeter <= 0 { fatal("badPointsPerMeter", "pointsPerMeter是\(s.pointsPerMeter)") }
        if s.usedFallbackScale {
            let scaleSource = s.defaultBalloonSizePercent > 0 ? "按设置中的屏宽百分比" : "暂按未配置的参考屏宽"
            warn("fallbackScale", "主屏没有物理尺寸（无EDID），比例\(scaleSource)换算（Q7）")
        }
        if let expected = s.expectedDisplayScale, s.displayScale > 0,
           abs(expected - s.displayScale) / max(expected, 1e-12) > 1e-6 {
            fatal("displayScaleDrift",
                  String(format: "displayScale是%.6f，按「默认气球大小%.3f%%」应当是%.6f（差%.1f%%）。"
                         + "这会让米到点的换算整体缩放一次，已有气球的屏幕位置随之整体位移",
                         s.displayScale, s.defaultBalloonSizePercent, expected,
                         (s.displayScale / expected - 1) * 100))
        }
        // 仅主屏时世界一律按硬边界（`AppDelegate.effectiveBoundaryMode`，需求方2026-09-18），
        // 与设置里那一栏不一致是**有意的**，不该报成异常。
        let expectedBoundary: BoundaryMode = s.mainDisplayOnly ? .hard : s.multiDisplayMode
        if expectedBoundary != s.boundaryMode {
            warn("boundaryModeMismatch", "按设置应当用\(expectedBoundary.rawValue)边界"
                 + (s.mainDisplayOnly ? "（仅主屏强制硬边界，界面选的是\(s.multiDisplayMode.rawValue)）" : "")
                 + "，世界在用的是\(s.boundaryMode.rawValue)")
        }
        if s.regions.count != s.selectedDisplayIDs.count {
            fatal("regionCountMismatch", "允许区域\(s.regions.count)个，参与显示器\(s.selectedDisplayIDs.count)块")
        }
        if s.regions.isEmpty && !s.screens.isEmpty {
            fatal("noRegions", "有\(s.screens.count)块屏幕却没有任何允许区域，世界会认为「没有显示器」")
        }
        // 区域与屏幕矩形必须只差一个pointsPerMeter
        for r in s.regions {
            guard let screen = s.screens.first(where: { $0.displayID == r.id }), s.pointsPerMeter > 0 else { continue }
            let expected = BoardRect(x: Double(screen.frame.minX) / s.pointsPerMeter,
                                     y: Double(screen.frame.minY) / s.pointsPerMeter,
                                     width: Double(screen.frame.width) / s.pointsPerMeter,
                                     height: Double(screen.frame.height) / s.pointsPerMeter)
            if abs(expected.minX - r.frame.minX) > 1e-6 || abs(expected.minY - r.frame.minY) > 1e-6
                || abs(expected.width - r.frame.width) > 1e-6 || abs(expected.height - r.frame.height) > 1e-6 {
                fatal("regionScaleMismatch", "显示器\(r.id)的区域\(fmt(r.frame))对不上屏幕矩形换算结果\(fmt(expected))")
            }
        }
        let dead = deadZoneArea(regions: s.regions)
        if dead > 1e-6 {
            let total = s.regions.reduce(0.0) { $0 + $1.frame.width * $1.frame.height }
            warn("boundingBoxDeadZone",
                 String(format: "各屏外接矩形比各屏面积之和多%.3f m²（占%.1f%%）。出生位置在外接矩形上随机，"
                        + "落进死区的气球不属于任何显示器，屏幕上看不到（`PhysicsWorld.spawnPosition`用的是`allowedBounds`）",
                        dead, total > 0 ? dead / total * 100 : 0))
        }

        // 3. 气球
        //
        // 「广域」模式按设计（算法设计5.6）允许气球待在各屏外接矩形里的任意位置、屏外顶点不绘制，
        // 所以那个模式下「在区域外」「退回最近的表面」只算可疑；其余四种模式下逐屏成墙，
        // 气球跑到区域外就是缺陷。
        let outsideIsByDesign = s.boundaryMode == .wideArea
        for b in s.balloons {
            let inside = s.regions.contains { $0.frame.contains(b.centroidWorld) }
            if !inside && !s.regions.isEmpty {
                let detail = "气球\(b.id)（\(b.shape)／\(b.layer.rawValue)）质心\(fmt(b.centroidWorld))落在所有允许区域之外"
                if outsideIsByDesign { warn("balloonOutsideAllRegions", detail) }
                else { fatal("balloonOutsideAllRegions", detail) }
            }
            let onScreen = s.screens.contains { $0.frame.contains(b.centroidPoints) }
            if !onScreen && !s.screens.isEmpty {
                let detail = "气球\(b.id)质心换算到\(fmt(b.centroidPoints))，不在任何屏幕矩形里"
                if outsideIsByDesign { warn("balloonOutsideAllScreens", detail) }
                else { fatal("balloonOutsideAllScreens", detail) }
            }
            guard !s.surfaces.isEmpty else { continue }
            let pick = surfaceIndex(centerPoints: b.centroidPoints, layer: b.layer, surfaces: s.surfaces)
            if pick.index == nil {
                fatal("balloonWithoutSurface", "气球\(b.id)的层级\(b.layer.rawValue)没有任何表面")
            } else if pick.usedFallback {
                let picked = s.surfaces[pick.index!]
                let detail = "气球\(b.id)质心\(fmt(b.centroidPoints))不在任何同层级表面里，退回了最近的显示器\(picked.displayID)"
                    + "的表面（\(fmt(picked.screenFrame))），会被那块屏幕的边缘裁掉"
                if outsideIsByDesign { warn("balloonOnFallbackSurface", detail) }
                else { fatal("balloonOnFallbackSurface", detail) }
            }
        }
        // 「归属正确、区域正确，但屏幕上根本看不见」这一形态原来一条判据都盖不到：气球在区域内、
        // 在正确的表面上，只是被换算得只有一两个点宽（0.10.0 实机就是这样，`displayScale`被
        // 老配置里钉住的「默认气球大小0.1%」算成4.96 pt/m，一只球1.5点）。门限取4点：
        // 比这更小的球在retina屏上只剩几个像素、又是半透明的，等于没画。
        for b in s.balloons where s.pointsPerMeter > 0 {
            let w = b.boxWorld.width * s.pointsPerMeter
            let h = b.boxWorld.height * s.pointsPerMeter
            guard w > 0 || h > 0 else { continue }
            if max(w, h) < DisplayDiagnostics.minVisibleBalloonPoints {
                fatal("balloonTooSmallToSee",
                      String(format: "气球%d在屏幕上只有%.2f×%.2f点（换算比例%.4f pt/m、默认气球大小%.4f%%），肉眼看不见",
                             b.id, w, h, s.pointsPerMeter, s.defaultBalloonSizePercent))
            }
        }
        if !s.balloons.isEmpty && !s.registeredShapes.isEmpty {
            let unknown = s.balloons.filter { !s.registeredShapes.contains($0.shape) }
            if !unknown.isEmpty {
                fatal("shapeNotRegistered",
                      "气球\(unknown.map { String($0.id) }.joined(separator: "、"))的形状没有在渲染器里注册，`render`会整只跳过")
            }
        }
        // 4. 帧循环（轨八）。三条都只在**测量过**（`secondsSinceLastFrameTick != nil`）时才判，
        //    离屏构造的快照默认不带这一项，既有判据一条不受影响。
        if let idleSeconds = s.secondsSinceLastFrameTick, s.powerLevel < .frozen {
            if !s.hasDisplayLink {
                fatal("noDisplayLink", "没有CADisplayLink（`NSScreen.main`为nil时建不出来），帧循环整个不会跑")
            } else if s.displayLinkPaused {
                fatal("displayLinkPaused",
                      "CADisplayLink处于isPaused，而当前档位是\(s.powerLevel.description)（<frozen，本该在跑）")
            }
            if idleSeconds > AppDelegate.frameLoopStallSeconds {
                fatal("frameLoopStalled",
                      String(format: "距上一次frameTick已经%.1f秒（档位%@，门限%.1f秒）。"
                             + "渲染、点击穿透、自检落盘全挂在这条回调下面：它停了，屏幕上就一直是空的，"
                             + "而覆盖窗口的ignoresMouseEvents会永久停在当时那一刻的值上",
                             idleSeconds, s.powerLevel.description, AppDelegate.frameLoopStallSeconds))
            }
        }
        if s.frameLoopStallCount > 0 {
            warn("frameLoopStallRecovered", "看门狗已经重建过\(s.frameLoopStallCount)次CADisplayLink（帧循环曾经停摆）")
        }
        if !s.rendererHasDevice { fatal("noRenderer", "渲染器没有Metal设备") }
        if s.renderingSuspended && !s.balloons.isEmpty { warn("renderingSuspended", "渲染处于「中止」状态（性能警报后行为），需要「重启渲染」") }
        return out
    }

    // MARK: 文本报告

    static func report(_ s: DisplayStateSnapshot, anomalies: [DisplayAnomaly]? = nil) -> String {
        let list = anomalies ?? analyze(s)
        var out: [String] = []
        let stamp = DisplayDiagnostics.stampFormatter.string(from: s.capturedAt)
        out.append("BalloonSpace 显示器状态快照")
        out.append("时间：\(stamp)")
        out.append("原因：\(s.reason)")
        out.append("版本：\(s.appVersion)　构建：\(s.buildRevision)")
        out.append("")

        out.append("== 结论 ==")
        if list.isEmpty {
            out.append("没有发现异常。")
        } else {
            for a in list { out.append("[\(a.severity.rawValue)] \(a.code)：\(a.detail)") }
        }
        out.append("")

        out.append("== 设置 ==")
        out.append("仅在主显示器上运行：\(s.mainDisplayOnly ? "开" : "关")")
        out.append("多显示器行为：\(s.multiDisplayMode.rawValue)　世界边界模式：\(s.boundaryMode.rawValue)"
                   + (s.mainDisplayOnly ? "（仅主屏：强制硬边界）" : ""))
        out.append("选定显示器（设置）：\(s.configuredSelectedDisplayIDs.isEmpty ? "（空，表示全部）" : s.configuredSelectedDisplayIDs.map(String.init).joined(separator: "、"))")
        out.append(String(format: "默认气球大小：%.4f%%", s.defaultBalloonSizePercent))
        out.append(String(format: "displayScale：%.6f%@", s.displayScale,
                          s.expectedDisplayScale.map { String(format: "（按设置应为%.6f）", $0) } ?? ""))
        out.append(String(format: "pointsPerMeter：%.4f%@", s.pointsPerMeter, s.usedFallbackScale ? "（无EDID兜底）" : ""))
        out.append("渲染中止：\(s.renderingSuspended ? "是" : "否")　世界暂停：\(s.isPaused ? "是" : "否")　追踪到的窗口：\(s.trackedWindowCount)")
        if let authority = s.world2Authority {
            out.append("2.x权威状态：\(authority)　2.x失败：\(s.world2Failure ?? "无")")
        }
        out.append("节能档位：\(s.powerLevel.description)"
                   + "　CADisplayLink：\(s.hasDisplayLink ? (s.displayLinkPaused ? "在但已暂停" : "在") : "**没有**")"
                   + "　距上一帧：" + (s.secondsSinceLastFrameTick.map { String(format: "%.2f 秒", $0) } ?? "（未测量）")
                   + "　看门狗重建次数：\(s.frameLoopStallCount)")
        out.append("已注册形状：\(s.registeredShapes.isEmpty ? "（无）" : s.registeredShapes.sorted().joined(separator: "、"))")
        out.append("")

        out.append("== NSScreen（\(s.screens.count)块） ==")
        for scr in s.screens {
            out.append("displayID=\(scr.displayID)\(scr.isMain ? "（主）" : "")"
                       + "　frame=\(fmt(scr.frame))　visibleFrame=\(fmt(scr.visibleFrame))"
                       + String(format: "　backingScale=%.2f　物理宽=%.1f mm", scr.backingScaleFactor, scr.physicalWidthMillimeters)
                       + (scr.isInMirrorSet ? "　**镜像组**" : ""))
        }
        out.append("")

        out.append("== 参与的显示器与允许区域（\(s.regions.count)个） ==")
        out.append("参与的displayID：\(s.selectedDisplayIDs.map(String.init).joined(separator: "、"))")
        for r in s.regions {
            out.append("region id=\(r.id)　frame（米）=\(fmt(r.frame))"
                       + String(format: "　面积=%.4f m²", r.frame.width * r.frame.height))
        }
        if s.regions.count > 1 {
            let dead = deadZoneArea(regions: s.regions)
            out.append(String(format: "外接矩形死区面积：%.4f m²", dead))
        }
        out.append("")

        out.append("== 覆盖表面（\(s.surfaces.count)张） ==")
        for f in s.surfaces {
            out.append("显示器\(f.displayID)／\(f.layer.rawValue)"
                       + "　screenFrame=\(fmt(f.screenFrame))　window=\(fmt(f.windowFrame))"
                       + "　visible=\(f.windowIsVisible)　level=\(f.windowLevel)　穿透=\(f.ignoresMouseEvents)"
                       + "　device=\(f.hasMetalDevice ? f.metalDeviceName : "nil")"
                       + "　drawableSize=\(fmt(f.drawableSize))"
                       + String(format: "　contentsScale=%.2f", f.contentsScale)
                       + "　上帧有内容=\(f.hadContent)")
        }
        out.append("")

        out.append("== 气球（\(s.balloons.count)只） ==")
        out.append("编号\t形状\t层级\t质心（米）\t质心（点）\t所在region\t画到哪张表面")
        for b in s.balloons {
            let region = s.regions.first { $0.frame.contains(b.centroidWorld) }
            let pick = surfaceIndex(centerPoints: b.centroidPoints, layer: b.layer, surfaces: s.surfaces)
            let target: String
            if let i = pick.index {
                target = "显示器\(s.surfaces[i].displayID)／\(s.surfaces[i].layer.rawValue)" + (pick.usedFallback ? "（退回！）" : "")
            } else {
                target = "无"
            }
            out.append("\(b.id)\t\(b.shape)\t\(b.layer.rawValue)\t\(fmt(b.centroidWorld))\t\(fmt(b.centroidPoints))"
                       + "\t\(region.map { "id=\($0.id)" } ?? "**区域外**")\t\(target)")
        }
        out.append("")
        return out.joined(separator: "\n")
    }

    /// 把App现有的后端诊断状态附到显示快照。不会从命令行参数推断后端状态。
    static func addingWorld2Status(to snapshot: DisplayStateSnapshot,
                                   authority: String,
                                   failure: String?) -> DisplayStateSnapshot {
        var result = snapshot
        result.world2Authority = authority
        result.world2Failure = failure
        return result
    }

    // MARK: 落盘

    static var logDirectory: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Logs/" + NC7OrdinaryAppCandidate.applicationSupportName, isDirectory: true)
    }

    /// 时间戳格式化（`RetreatDiagnostics`也用同一份，两种快照的抬头才是一致的）。
    static func stamp(_ d: Date) -> String { stampFormatter.string(from: d) }
    static func fileStamp(_ d: Date) -> String { fileStampFormatter.string(from: d) }

    private static let stampFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd HH:mm:ss.SSS"
        return f
    }()

    private static let fileStampFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyyMMdd-HHmmss"
        return f
    }()

    /// 把快照写成一个文件并返回路径。需求方只要把这个文件发过来就够，不必去Console里翻日志。
    @discardableResult
    static func write(_ snapshot: DisplayStateSnapshot, anomalies: [DisplayAnomaly]? = nil,
                      directory: URL? = nil) -> URL? {
        let dir = directory ?? logDirectory
        do {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        } catch {
            NSLog("BalloonSpace: 建不出诊断日志目录%@：%@", dir.path, String(describing: error))
            return nil
        }
        let name = "display-state-\(fileStampFormatter.string(from: snapshot.capturedAt)).log"
        let url = dir.appendingPathComponent(name)
        let text = report(snapshot, anomalies: anomalies)
        do {
            try text.data(using: .utf8)?.write(to: url, options: .atomic)
        } catch {
            NSLog("BalloonSpace: 写不出诊断日志%@：%@", url.path, String(describing: error))
            return nil
        }
        return url
    }

    // MARK: 格式化

    static func fmt(_ r: NSRect) -> String {
        String(format: "(%.1f, %.1f, %.1f×%.1f)", r.minX, r.minY, r.width, r.height)
    }
    static func fmt(_ r: BoardRect) -> String {
        String(format: "(%.4f, %.4f, %.4f×%.4f)", r.minX, r.minY, r.width, r.height)
    }
    static func fmt(_ p: NSPoint) -> String { String(format: "(%.1f, %.1f)", p.x, p.y) }
    static func fmt(_ v: Vector2) -> String { String(format: "(%.4f, %.4f)", v.x, v.y) }
    static func fmt(_ s: CGSize) -> String { String(format: "%.0f×%.0f", s.width, s.height) }

    private static func rectsAlmostEqual(_ a: NSRect, _ b: NSRect) -> Bool {
        abs(a.minX - b.minX) < 1 && abs(a.minY - b.minY) < 1
            && abs(a.width - b.width) < 1 && abs(a.height - b.height) < 1
    }
}

/// `surfaceIndex`既要能吃诊断探针、也要能吃`LayerManager`里带引用的`Surface`，用这个最小协议对接。
protocol SurfaceProbeLike {
    var probeLayer: BalloonLayer { get }
    var probeScreenFrame: NSRect { get }
}

extension SurfaceProbe: SurfaceProbeLike {
    var probeLayer: BalloonLayer { layer }
    var probeScreenFrame: NSRect { screenFrame }
}

// MARK: - 从活对象抓一份

extension DisplayDiagnostics {
    /// 真机路径：从`DisplayManager`、`LayerManager`与世界快照抓一份完整状态。
    static func capture(reason: String, displays: DisplayManager, layers: LayerManager,
                        snapshot: WorldSnapshot?, settings: AppSettings,
                        boundaryMode: BoundaryMode, renderingSuspended: Bool,
                        trackedWindowCount: Int, appVersion: String, buildRevision: String,
                        expectedDisplayScale: Double?,
                        frameLoop: (level: PowerLevel, secondsSinceLastTick: Double?,
                                    hasLink: Bool, linkPaused: Bool, stallCount: Int)? = nil)
        -> DisplayStateSnapshot {
        var out = DisplayStateSnapshot()
        out.reason = reason
        if let frameLoop {
            out.powerLevel = frameLoop.level
            out.secondsSinceLastFrameTick = frameLoop.secondsSinceLastTick
            out.hasDisplayLink = frameLoop.hasLink
            out.displayLinkPaused = frameLoop.linkPaused
            out.frameLoopStallCount = frameLoop.stallCount
        }
        out.appVersion = appVersion
        out.buildRevision = buildRevision
        out.screens = NSScreen.screens.map { screen in
            let id = displays.displayID(of: screen)
            return ScreenProbe(displayID: Int(id), frame: screen.frame, visibleFrame: screen.visibleFrame,
                               backingScaleFactor: Double(screen.backingScaleFactor),
                               physicalWidthMillimeters: Double(CGDisplayScreenSize(id).width),
                               isInMirrorSet: CGDisplayIsInMirrorSet(id) != 0)
        }
        out.selectedDisplayIDs = displays.displays.map { $0.id }
        out.regions = displays.regions
        out.surfaces = layers.surfaceProbes
        out.pointsPerMeter = displays.pointsPerMeter
        out.displayScale = displays.displayScale
        out.usedFallbackScale = displays.usedFallbackScale
        out.mainDisplayOnly = settings.mainDisplayOnly
        out.multiDisplayMode = settings.multiDisplayMode
        out.configuredSelectedDisplayIDs = settings.selectedDisplayIDs
        out.boundaryMode = boundaryMode
        out.defaultBalloonSizePercent = settings.defaultBalloonSizePercent
        out.expectedDisplayScale = expectedDisplayScale
        out.renderingSuspended = renderingSuspended
        out.isPaused = snapshot?.isPaused ?? false
        out.rendererHasDevice = layers.renderer?.device != nil
        out.registeredShapes = Array(layers.renderer?.registeredShapes ?? [])
        out.trackedWindowCount = trackedWindowCount
        out.balloons = (snapshot?.balloons ?? []).map { b in
            var minX = Double.infinity, minY = Double.infinity
            var maxX = -Double.infinity, maxY = -Double.infinity
            for v in b.vertices {
                minX = min(minX, Double(v.x)); maxX = max(maxX, Double(v.x))
                minY = min(minY, Double(v.y)); maxY = max(maxY, Double(v.y))
            }
            let box = b.vertices.isEmpty ? BoardRect(x: 0, y: 0, width: 0, height: 0)
                : BoardRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
            let centroid = Vector2(x: Double(b.centroid.x), y: Double(b.centroid.y))
            return BalloonProbe(id: b.id, shape: b.shape.rawValue, layer: b.layer,
                                centroidWorld: centroid, centroidPoints: displays.toPoints(centroid),
                                boxWorld: box, fillRatio: b.fillRatio)
        }
        return out
    }
}

// MARK: - 退避诊断（需求方2026-09-18：「退避到窗口后方之后不会自动返回普通层」）

/// `balloonctl retreat`的报告与落盘。与`DisplayDiagnostics`同一套风格与同一个目录，
/// 需求方复现时跑一条命令、把文件发过来就够。
///
/// 数据全部来自`WorldSnapshot.retreatDiagnostics`（物理线程算好放进快照，IF-2），
/// 这里只负责排版，不重算任何判据——诊断与真实判定一分岔，这类缺陷就再也抓不到了。
enum RetreatDiagnostics {
    struct Snapshot {
        var capturedAt = Date()
        var reason: String
        var appVersion: String
        var buildRevision: String
        var tick: Int
        var simTime: Double
        var isPaused: Bool
        var trackedWindowCount: Int
        /// 退避相关的几条设置，照抄当前生效值。
        var retreatBehindEnabled: Bool
        var retreatFrontEnabled: Bool
        var retreatCoverageThreshold: Double
        var retreatCoverageHysteresis: Double
        var squeezeThreshold: Double
        var areaDeficitThreshold: Double
        var balloons: [RetreatDiagnostic]
    }

    /// 需要人看一眼的行：非普通层、且不是「用户显式摆的」也不是「贴住」。
    static func suspicious(_ s: Snapshot) -> [RetreatDiagnostic] {
        s.balloons.filter { $0.layer != .normal && !$0.layerIsExplicit && !$0.isPinned }
    }

    static func report(_ s: Snapshot) -> String {
        var out: [String] = []
        out.append("BalloonSpace 退避状态快照")
        out.append("时间：\(DisplayDiagnostics.stamp(s.capturedAt))")
        out.append("原因：\(s.reason)")
        out.append("版本：\(s.appVersion)　构建：\(s.buildRevision)")
        out.append(String(format: "世界：tick=%d　simTime=%.3f s　暂停=%@　追踪到的窗口=%d",
                          s.tick, s.simTime, s.isPaused ? "是" : "否", s.trackedWindowCount))
        out.append("")

        out.append("== 结论 ==")
        let bad = suspicious(s)
        if s.balloons.isEmpty {
            out.append("当前没有气球。")
        } else if bad.isEmpty {
            out.append("没有停在非普通层的气球（显式摆放与贴住的不算）。")
        } else {
            for b in bad { out.append("气球\(b.id)（\(b.shape.rawValue)，\(b.layer.rawValue)）：\(b.verdict)") }
        }
        out.append("")

        out.append("== 退避设置 ==")
        out.append("向后方退避：\(s.retreatBehindEnabled ? "开" : "关")　向前方退避：\(s.retreatFrontEnabled ? "开" : "关")")
        out.append(String(format: "遮盖阈值=%.3f　遮盖回滞=%.3f　→ 返回线（遮盖比低于它才回去）=%.3f",
                          s.retreatCoverageThreshold, s.retreatCoverageHysteresis,
                          RetreatStateMachine.coverageReleaseThreshold(threshold: s.retreatCoverageThreshold,
                                                                       hysteresis: s.retreatCoverageHysteresis)))
        out.append(String(format: "最大挤压量（窗口）=%@　面积亏空门限=%@",
                          fmtLimit(s.squeezeThreshold), fmtLimit(s.areaDeficitThreshold)))
        out.append(String(format: "返回门限：挤压=%.2f（致压窗口重叠比）　压扁／后层出生=%.2f（全部普通层窗口重叠比）　拥挤=1.00（拥挤度）",
                          RetreatStateMachine.squeezeReleaseMaxOverlap, PhysicsWorld.crushReleaseMaxOverlap))
        out.append("")

        out.append("== 逐只气球（\(s.balloons.count)只） ==")
        out.append("编号\t形状\t层级\t显式\t贴住\t退避\t原因\t进入帧\t已退避s\t致压窗\t仍在表\t遮盖比/线\t全窗重叠/限\t致压重叠/限\t拥挤度\t亏空\t挤压量\t判据已成立")
        for b in s.balloons {
            out.append([
                "\(b.id)", b.shape.rawValue, b.layer.rawValue,
                b.layerIsExplicit ? "是" : "否", b.isPinned ? "是" : "否", b.isRetreated ? "是" : "否",
                b.reason, b.enteredTick < 0 ? "-" : "\(b.enteredTick)",
                String(format: "%.2f", b.retreatedSeconds),
                b.blockerIDs.isEmpty ? "-" : b.blockerIDs.map(String.init).joined(separator: ","),
                b.blockersStillTracked.isEmpty ? "-" : b.blockersStillTracked.map(String.init).joined(separator: ","),
                String(format: "%.3f/%.3f", b.coverage, b.coverageReleaseBelow),
                String(format: "%.3f/%.2f", b.allWindowOverlap, b.allWindowOverlapLimit),
                String(format: "%.3f/%.2f", b.blockerOverlap, b.blockerOverlapLimit),
                String(format: "%.3f", b.crowding),
                String(format: "%.3f", b.areaDeficit),
                String(format: "%.3f", b.worstSqueeze),
                b.isRetreated ? (b.releaseSatisfied ? "是" : "否") : "-",
            ].joined(separator: "\t"))
        }
        out.append("")

        out.append("== 逐只结论 ==")
        for b in s.balloons { out.append("气球\(b.id)：\(b.verdict)") }
        out.append("")
        return out.joined(separator: "\n")
    }

    private static func fmtLimit(_ v: Double) -> String {
        v.isFinite ? String(format: "%.3f", v) : "∞（这一条已关）"
    }

    /// 写成一个文件并返回路径，命名与`display-state-<时间>.log`同一口径。
    @discardableResult
    static func write(_ snapshot: Snapshot, directory: URL? = nil) -> URL? {
        let dir = directory ?? DisplayDiagnostics.logDirectory
        do {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        } catch {
            NSLog("BalloonSpace: 建不出诊断日志目录%@：%@", dir.path, String(describing: error))
            return nil
        }
        let url = dir.appendingPathComponent("retreat-state-\(DisplayDiagnostics.fileStamp(snapshot.capturedAt)).log")
        do {
            try report(snapshot).data(using: .utf8)?.write(to: url, options: .atomic)
        } catch {
            NSLog("BalloonSpace: 写不出诊断日志%@：%@", url.path, String(describing: error))
            return nil
        }
        return url
    }
}
