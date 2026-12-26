import AppKit
import BalloonCore

/// 显示器与坐标换算：世界坐标（米，y向上）与AppKit全局点坐标（主屏左下为原点，y向上）只差一个缩放。
/// 默认显示比例1:8（12英寸气球在屏幕上1.5英寸）：1米世界 = 125 mm屏幕物理长度；屏幕物理尺寸取`CGDisplayScreenSize`，
/// 无EDID时按设置中的屏宽百分比换算；未设置才保留历史参考比例（Q7）。
final class DisplayManager {
    struct DisplayInfo: Sendable {
        var id: Int
        var frame: NSRect
        var region: DisplayRegion
    }

    private struct AtomicSnapshot: Sendable {
        var pointsPerMeter: Double = 1
        var displays: [DisplayInfo] = []
        var mode: BoundaryMode = .hard
    }

    private let stateLock = NSLock()
    private var snapshot = AtomicSnapshot()

    /// 多显示器行为（需求4.1.4.1五种模式，P5接入）。决定哪些屏幕参与，以及允许区域怎么算。
    var mode: BoundaryMode {
        get { stateLock.withLock { snapshot.mode } }
        set { stateLock.withLock { snapshot.mode = newValue } }
    }
    /// 「选定显示器」模式下参与的显示器ID；空表示全部。
    var selectedDisplayIDs: [Int] = []
    /// 只用主显示器（诊断与早期测试用；设置接入后默认false）。
    var mainOnly = false
    /// 每米世界对应的点数。
    var pointsPerMeter: Double {
        stateLock.withLock { snapshot.pointsPerMeter }
    }
    var onScaleSourceChanged: ((Bool) -> Void)?
    private(set) var usedFallbackScale = false {
        didSet {
            if usedFallbackScale != oldValue { onScaleSourceChanged?(usedFallbackScale) }
        }
    }
    /// 显示比例（世界1 m对应的屏幕物理长度，米）。
    var displayScale: Double = 1.0 / 8.0
    /// 无主屏物理尺寸时使用的原始设置；0表示尚未配置。
    var defaultBalloonSizePercent = 0.0

    var displays: [DisplayInfo] {
        stateLock.withLock { snapshot.displays }
    }


    func refresh() {
        let screens = NSScreen.screens
        let currentMode = stateLock.withLock { snapshot.mode }
        guard let main = screens.first(where: { $0.frame.origin == .zero }) ?? screens.first else {
            stateLock.withLock { snapshot.displays = [] }
            usedFallbackScale = false
            return
        }
        let mainID = displayID(of: main)
        let probes = screens.map { screen -> ScreenProbe in
            let id = displayID(of: screen)
            return ScreenProbe(displayID: Int(id), frame: screen.frame, visibleFrame: screen.visibleFrame,
                               backingScaleFactor: Double(screen.backingScaleFactor),
                               physicalWidthMillimeters: Double(CGDisplayScreenSize(id).width))
        }
        let mainProbe = probes.first { $0.displayID == Int(mainID) } ?? probes[0]
        let scale = DisplayManager.pointsPerMeter(main: mainProbe, displayScale: displayScale,
                                                  defaultBalloonSizePercent: defaultBalloonSizePercent)
        let ppm = scale.value
        let selectedIDs = Set(DisplayManager.select(screens: probes, mainOnly: mainOnly, mode: currentMode,
                                                   selectedDisplayIDs: selectedDisplayIDs,
                                                   mainDisplayID: mainProbe.displayID).map { $0.displayID })
        // 按`NSScreen.screens`的顺序保留被选中的那些。**要去重**：镜像显示器可能共用一个displayID，
        // 重复的话每块屏会建出两组表面与两个同id的区域，`LayerManager`的表面数判据也会对不上。
        var seen = Set<Int>()
        let nextDisplays: [DisplayInfo] = screens.compactMap { screen in
            let id = Int(displayID(of: screen))
            guard selectedIDs.contains(id), seen.insert(id).inserted else { return nil }
            let worldFrame = BoardRect(x: Double(screen.frame.minX) / ppm,
                                       y: Double(screen.frame.minY) / ppm,
                                       width: Double(screen.frame.width) / ppm,
                                       height: Double(screen.frame.height) / ppm)
            return DisplayInfo(id: id, frame: screen.frame, region: DisplayRegion(id: id, frame: worldFrame))
        }
        stateLock.withLock {
            snapshot = AtomicSnapshot(pointsPerMeter: ppm, displays: nextDisplays, mode: currentMode)
        }
        usedFallbackScale = scale.usedFallback
    }

    // MARK: 纯函数（产品与离屏测试共用）
    //
    // 多屏路径在本机（单屏）复现不了，把「哪些屏幕参与」「米到点的比例」「屏幕矩形到允许区域」
    // 三步抽成纯函数之后，测试可以用构造出来的`ScreenProbe`数组跑任意布局（左右相邻、上下相邻、
    // 分辨率不同、主屏在右的负坐标……），而跑的是产品代码本身，不是测试里另写的一份。

    /// 按**逻辑分辨率**（参考16" MBP逻辑点密度）缩放气球，避免外接显示器仅凭物理尺寸mm放大/缩小气球。
    static func pointsPerMeter(main: ScreenProbe, displayScale: Double,
                               defaultBalloonSizePercent: Double = 0) -> (value: Double, usedFallback: Bool) {
        if displayScale > 0 {
            return (SettingsStore.referenceLogicalPointsPerMM * displayScale * 1000.0, false)
        }
        if defaultBalloonSizePercent > 0 {
            let diameterPoints = Double(main.frame.width) * (defaultBalloonSizePercent / 100)
            return (diameterPoints / PhysicsConstants.standardDiameter, true)
        }
        // Unconfigured startup keeps its existing reference width until a preference is available.
        return (Double(main.frame.width) / 2.317, true)
    }

    /// 哪些屏幕参与（需求4.1.4.1 + 决策99）：「仅在主显示器上运行」优先，其次才是五种模式，
    /// 其中只有「选定显示器」会再筛一遍。
    static func select(screens: [ScreenProbe], mainOnly: Bool, mode: BoundaryMode,
                       selectedDisplayIDs: [Int], mainDisplayID: Int) -> [ScreenProbe] {
        guard !screens.isEmpty else { return [] }
        let main = screens.first { $0.displayID == mainDisplayID } ?? screens[0]
        if mainOnly { return [main] }
        if mode == .selectedDisplays {
            let wanted = Set(selectedDisplayIDs)
            let picked = screens.filter { wanted.contains($0.displayID) }
            return picked.isEmpty ? [main] : picked
        }
        return screens
    }

    /// 屏幕矩形（点）到允许区域（米）。
    static func regions(screens: [ScreenProbe], pointsPerMeter: Double) -> [DisplayRegion] {
        guard pointsPerMeter > 0 else { return [] }
        return screens.map { s in
            DisplayRegion(id: s.displayID,
                          frame: BoardRect(x: Double(s.frame.minX) / pointsPerMeter,
                                           y: Double(s.frame.minY) / pointsPerMeter,
                                           width: Double(s.frame.width) / pointsPerMeter,
                                           height: Double(s.frame.height) / pointsPerMeter))
        }
    }

    // MARK: 屏幕重配（轨八，需求方2026-09-18 第21条）
    //
    // 三条判据全部做成纯函数，理由与上面那三条相同：插拔显示器在本机复现不了，但把
    // 「多条通知怎么合并」「气球位置怎么从旧布局落到新布局」「什么时候该放弃正路走兜底」
    // 抽出来之后，测试可以用构造的区域序列（双屏→镜像单屏→单屏、1x↔2x、主屏换位）
    // 直接驱动产品代码本身。

    /// 主屏那一块允许区域（米）。AppKit 里主屏的 frame 原点恒为 (0, 0)，区域只是 frame 除以
    /// `pointsPerMeter`，所以主屏区域就是原点在 (0, 0) 的那一块；找不到时退回第一块
    /// （`refresh()` 找主屏用的也是同一条口径）。
    static func mainRegion(of regions: [DisplayRegion]) -> BoardRect? {
        let main = regions.first { abs($0.frame.minX) < 1e-9 && abs($0.frame.minY) < 1e-9 }
        return (main ?? regions.first)?.frame
    }

    /// 屏幕重配后气球位置的映射规则（**一句话**：按在旧主屏区域里的相对位置，两轴各自归一化，
    /// 落到新主屏区域的同一相对位置，再夹回新区域内、四边各留 `margin`）。
    ///
    /// 为什么按相对位置而不是保留米坐标：允许区域的米数跟着主屏的**物理宽度**走
    /// （`pointsPerMeter` 由 `CGDisplayScreenSize` 定），换一块屏幕时区域会整体缩放一次
    /// （需求方实测那一次是 3.32×1.87 m 变成 3.32×2.16 m，接外接 4K 那一次差 4.14 倍）。
    /// 保留米坐标的话，屏幕变小时一大半气球落到区域外（诊断里的 `balloonOutsideAllRegions`），
    /// 屏幕变大时全部挤在左下角。按相对位置映射之后「原来在右上角的还在右上角」。
    ///
    /// `margin` 取气球自身的半宽：夹回来的球整只在可见区域里，而不是贴着边缘露一半。
    /// 旧区域退化（宽或高 ≤ 0，例如上一次就是零屏）时该轴取正中，不产生 NaN。
    static func remap(point: Vector2, from old: BoardRect, to new: BoardRect, margin: Double = 0) -> Vector2 {
        func axis(_ v: Double, _ oldMin: Double, _ oldSize: Double, _ newMin: Double, _ newSize: Double) -> Double {
            let ratio = oldSize > 0 ? min(max((v - oldMin) / oldSize, 0), 1) : 0.5
            let mapped = newMin + ratio * newSize
            // 区域本身比两倍 margin 还窄时（极端小屏）退回正中，不做负宽度的夹取
            let m = newSize > 2 * margin ? margin : 0
            return min(max(mapped, newMin + m), newMin + newSize - m)
        }
        return Vector2(x: axis(point.x, old.minX, old.width, new.minX, new.width),
                       y: axis(point.y, old.minY, old.height, new.minY, new.height))
    }

    /// 两块区域是否已经等价（差在浮点噪声以内）。相等时重配不必动气球位置——需求方那一次插拔
    /// 实测连发了四条通知，其中三条的几何完全一样，每条都重映射一次会把球越推越偏。
    static func regionsEquivalent(_ a: BoardRect?, _ b: BoardRect?, tolerance: Double = 1e-6) -> Bool {
        guard let a, let b else { return a == nil && b == nil }
        return abs(a.minX - b.minX) < tolerance && abs(a.minY - b.minY) < tolerance
            && abs(a.width - b.width) < tolerance && abs(a.height - b.height) < tolerance
    }

    /// 正路走完之后，这一份几何是不是「其实没重建成」——是就走兜底（保持世界、整套重开渲染）。
    ///
    /// 三条：有屏幕却没算出允许区域、有屏幕却没建出表面、表面数对不上「屏数×层数」或者有层没绑
    /// Metal 设备（没绑设备时 `nextDrawable()` 恒为 nil，画了也看不见，决策98）。
    /// 零屏幕（合盖、切换中的一瞬间）不算失败：那时本来就该没有表面，屏幕回来时还有下一条通知。
    static func needsFallbackRestart(screenCount: Int, regionCount: Int,
                                     surfaceCount: Int, allSurfacesHaveDevice: Bool,
                                     layerCount: Int = BalloonLayer.allCases.count) -> Bool {
        guard screenCount > 0 else { return false }
        if regionCount == 0 { return true }
        if surfaceCount == 0 { return true }
        if surfaceCount != regionCount * layerCount { return true }
        return !allSurfacesHaveDevice
    }

    /// 当前选中的屏幕（表面只建在这些屏幕上）。
    var selectedScreens: [NSScreen] {
        // 必须与`displays`一一对应（同样去重）：`LayerManager.rebuild`按这个列表建表面，
        // 多出一块就会多出三张表面，诊断里的`surfaceCountMismatch`正是守这条。
        let ids = Set(displays.map { $0.id })
        var seen = Set<Int>()
        return NSScreen.screens.filter { screen in
            let id = Int(displayID(of: screen))
            return ids.contains(id) && seen.insert(id).inserted
        }
    }

    func displayID(of screen: NSScreen) -> CGDirectDisplayID {
        (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber).map { CGDirectDisplayID($0.uint32Value) } ?? CGMainDisplayID()
    }

    func toWorld(_ p: NSPoint) -> Vector2 {
        let ppm = pointsPerMeter
        return Vector2(x: Double(p.x) / ppm, y: Double(p.y) / ppm)
    }
    func toWorld(_ r: NSRect) -> BoardRect {
        let ppm = pointsPerMeter
        return BoardRect(x: Double(r.minX) / ppm, y: Double(r.minY) / ppm,
                         width: Double(r.width) / ppm, height: Double(r.height) / ppm)
    }
    func toPoints(_ v: Vector2) -> NSPoint {
        let ppm = pointsPerMeter
        return NSPoint(x: v.x * ppm, y: v.y * ppm)
    }
    func toPoints(_ v: SIMD2<Float>) -> NSPoint {
        let ppm = pointsPerMeter
        return NSPoint(x: Double(v.x) * ppm, y: Double(v.y) * ppm)
    }
    func metersFromPoints(_ pts: Double) -> Double { pts / pointsPerMeter }

    /// 传给世界的允许区域（算法设计5.6）：
    /// 「硬边界」「软边界」「选定显示器」逐屏各自成区，气球不跨屏（软边界另由世界对拖动中的气球放行）；
    /// 「连接」与「广域」把多屏合成一个区域，前者用并集、后者用外接矩形，世界据此建墙与横向吸引力。
    var regions: [DisplayRegion] {
        let snap = stateLock.withLock { snapshot }
        let all = snap.displays.map { $0.region }
        switch snap.mode {
        case .hard, .soft, .selectedDisplays:
            return all
        case .connected, .wideArea:
            return all
        }
    }

    /// 屏幕物理宽度（毫米），用于「默认气球大小」的百分比换算。
    var mainScreenWidthMillimeters: Double {
        guard let main = NSScreen.screens.first(where: { $0.frame.origin == .zero }) ?? NSScreen.screens.first else { return 0 }
        return Double(CGDisplayScreenSize(displayID(of: main)).width)
    }

    /// 主屏宽度（点）。
    var mainScreenWidthPoints: Double {
        guard let main = NSScreen.screens.first(where: { $0.frame.origin == .zero }) ?? NSScreen.screens.first else { return 0 }
        return Double(main.frame.width)
    }
}

/// 屏幕参数变化通知的合并（去抖，轨八）。
///
/// **为什么要合并**：macOS 在一次插拔里会连发多条 `didChangeScreenParametersNotification`。
/// 需求方 2026-09-18 那一次实测连发四条（21:23:56 / 21:24:04 / 21:24:13 / 21:24:16，
/// 日志在 `data/investigations/display-reconfiguration/`），其中前一条读到的还是旧几何、
/// 中间还可能出现「零屏」的一瞬间。每条都完整重建一次表面，既在中间态上建出错的几何，
/// 又要连着丢弃几次 Metal 层。
///
/// 规则做成纯值就是一句话：**最后一条为准**——一条通知到达后先等 `quietWindow` 秒，
/// 这段时间里再来一条就重新计时，静下来才真正执行一次。与实现里那个
/// 「取消并重排 `DispatchWorkItem`」的定时器逐条等价，所以测试测的就是产品行为。
enum ScreenChangeCoalescer {
    /// 去抖窗口（秒）。需求给的范围是 200 到 500 ms；取 0.4 s：比 macOS 一次插拔里相邻两条
    /// 通知的常见间隔（几十毫秒到一两百毫秒）宽，又远小于需求方实测那四条之间的 3 到 9 秒
    /// ——那四条是四次真正的几何变化，本来就该各执行一次。
    static let quietWindow: Double = 0.4

    /// 给一串通知时刻（秒，单调递增），返回真正该执行重配的时刻。
    static func executionTimes(notifications: [Double], quietWindow: Double = quietWindow) -> [Double] {
        var out: [Double] = []
        for (i, t) in notifications.enumerated() {
            let next = i + 1 < notifications.count ? notifications[i + 1] : Double.infinity
            // 下一条在静默窗口之内就会把这一次取消重排，只有窗口内没有后续的那一条才落地
            if next - t > quietWindow { out.append(t + quietWindow) }
        }
        return out
    }
}
