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
        let physical = CGDisplayScreenSize(mainID)
        if physical.width > 0 {
            let pointsPerMM = Double(main.frame.width) / Double(physical.width)
            pointsPerMeter = pointsPerMM * displayScale * 1000.0
            usedFallbackScale = false
        } else {
            pointsPerMeter = Double(main.frame.width) / 2.317
            usedFallbackScale = true
        }
        var selected: [NSScreen] = screens
        if mainOnly {
            selected = [main]
        } else if mode == .selectedDisplays && !selectedDisplayIDs.isEmpty {
            let wanted = Set(selectedDisplayIDs)
            let picked = screens.filter { wanted.contains(Int(displayID(of: $0))) }
            selected = picked.isEmpty ? [main] : picked
        }
        displays = selected.map { screen in
            let id = Int(displayID(of: screen))
            return DisplayInfo(id: id, frame: screen.frame, region: DisplayRegion(id: id, frame: toWorld(screen.frame)))
        }
    }

    /// 当前选中的屏幕（表面只建在这些屏幕上）。
    var selectedScreens: [NSScreen] {
        let ids = Set(displays.map { $0.id })
        return NSScreen.screens.filter { ids.contains(Int(displayID(of: $0))) }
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
