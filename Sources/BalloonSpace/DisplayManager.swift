import AppKit
import BalloonCore

/// 显示器与坐标换算：世界坐标（米，y向上）与AppKit全局点坐标（主屏左下为原点，y向上）只差一个缩放。
/// 默认显示比例1:8（12英寸气球在屏幕上1.5英寸）：1米世界 = 125 mm屏幕物理长度；屏幕物理尺寸取`CGDisplayScreenSize`，
/// 无EDID时退回「屏幕宽度当作13.6英寸屏的2.317 m」（Q7）。
final class DisplayManager {
    /// 多显示器行为（需求4.1.4.1五种模式，P5接入）。决定哪些屏幕参与，以及允许区域怎么算。
    var mode: BoundaryMode = .hard
    /// 「选定显示器」模式下参与的显示器ID；空表示全部。
    var selectedDisplayIDs: [Int] = []
    /// 只用主显示器（诊断与早期测试用；设置接入后默认false）。
    var mainOnly = false
    /// 每米世界对应的点数。
    private(set) var pointsPerMeter: Double = 1
    private(set) var usedFallbackScale = false
    /// 显示比例（世界1 m对应的屏幕物理长度，米）。
    var displayScale: Double = 1.0 / 8.0

    struct DisplayInfo {
        var id: Int
        var frame: NSRect
        var region: DisplayRegion
    }
    private(set) var displays: [DisplayInfo] = []

    func refresh() {
        let screens = NSScreen.screens
        guard let main = screens.first(where: { $0.frame.origin == .zero }) ?? screens.first else { return }
        let mainID = displayID(of: main)
        let probes = screens.map { screen -> ScreenProbe in
            let id = displayID(of: screen)
            return ScreenProbe(displayID: Int(id), frame: screen.frame, visibleFrame: screen.visibleFrame,
                               backingScaleFactor: Double(screen.backingScaleFactor),
                               physicalWidthMillimeters: Double(CGDisplayScreenSize(id).width))
        }
        let mainProbe = probes.first { $0.displayID == Int(mainID) } ?? probes[0]
        let scale = DisplayManager.pointsPerMeter(main: mainProbe, displayScale: displayScale)
        pointsPerMeter = scale.value
        usedFallbackScale = scale.usedFallback
        let selectedIDs = Set(DisplayManager.select(screens: probes, mainOnly: mainOnly, mode: mode,
                                                   selectedDisplayIDs: selectedDisplayIDs,
                                                   mainDisplayID: mainProbe.displayID).map { $0.displayID })
        // 按`NSScreen.screens`的顺序保留被选中的那些。**要去重**：镜像显示器可能共用一个displayID，
        // 重复的话每块屏会建出两组表面与两个同id的区域，`LayerManager`的表面数判据也会对不上。
        var seen = Set<Int>()
        displays = screens.compactMap { screen in
            let id = Int(displayID(of: screen))
            guard selectedIDs.contains(id), seen.insert(id).inserted else { return nil }
            return DisplayInfo(id: id, frame: screen.frame, region: DisplayRegion(id: id, frame: toWorld(screen.frame)))
        }
    }

    // MARK: 纯函数（产品与离屏测试共用）
    //
    // 多屏路径在本机（单屏）复现不了，把「哪些屏幕参与」「米到点的比例」「屏幕矩形到允许区域」
    // 三步抽成纯函数之后，测试可以用构造出来的`ScreenProbe`数组跑任意布局（左右相邻、上下相邻、
    // 分辨率不同、主屏在右的负坐标……），而跑的是产品代码本身，不是测试里另写的一份。

    /// 每米世界对应的点数：按主屏的物理宽度定；无EDID时退回「屏宽当作13.6英寸屏的2.317 m」（Q7）。
    static func pointsPerMeter(main: ScreenProbe, displayScale: Double) -> (value: Double, usedFallback: Bool) {
        if main.physicalWidthMillimeters > 0 {
            let pointsPerMM = Double(main.frame.width) / main.physicalWidthMillimeters
            return (pointsPerMM * displayScale * 1000.0, false)
        }
        return (Double(main.frame.width) / 2.317, true)
    }

    /// 哪些屏幕参与（需求4.1.4.1 + 决策99）：「仅在主显示器上运行」优先，其次才是五种模式，
    /// 其中只有「选定显示器」会再筛一遍。
    static func select(screens: [ScreenProbe], mainOnly: Bool, mode: BoundaryMode,
                       selectedDisplayIDs: [Int], mainDisplayID: Int) -> [ScreenProbe] {
        guard !screens.isEmpty else { return [] }
        let main = screens.first { $0.displayID == mainDisplayID } ?? screens[0]
        if mainOnly { return [main] }
        if mode == .selectedDisplays && !selectedDisplayIDs.isEmpty {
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

    func toWorld(_ p: NSPoint) -> Vector2 { Vector2(x: Double(p.x) / pointsPerMeter, y: Double(p.y) / pointsPerMeter) }
    func toWorld(_ r: NSRect) -> BoardRect {
        BoardRect(x: Double(r.minX) / pointsPerMeter, y: Double(r.minY) / pointsPerMeter,
                  width: Double(r.width) / pointsPerMeter, height: Double(r.height) / pointsPerMeter)
    }
    func toPoints(_ v: Vector2) -> NSPoint { NSPoint(x: v.x * pointsPerMeter, y: v.y * pointsPerMeter) }
    func toPoints(_ v: SIMD2<Float>) -> NSPoint { NSPoint(x: Double(v.x) * pointsPerMeter, y: Double(v.y) * pointsPerMeter) }
    func metersFromPoints(_ pts: Double) -> Double { pts / pointsPerMeter }

    /// 传给世界的允许区域（算法设计5.6）：
    /// 「硬边界」「软边界」「选定显示器」逐屏各自成区，气球不跨屏（软边界另由世界对拖动中的气球放行）；
    /// 「连接」与「广域」把多屏合成一个区域，前者用并集、后者用外接矩形，世界据此建墙与横向吸引力。
    var regions: [DisplayRegion] {
        let all = displays.map { $0.region }
        switch mode {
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
