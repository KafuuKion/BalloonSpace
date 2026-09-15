import AppKit
import BalloonCore

/// 显示器与坐标换算：世界坐标（米，y向上）与AppKit全局点坐标（主屏左下为原点，y向上）只差一个缩放。
/// 默认显示比例1:8（12英寸气球在屏幕上1.5英寸）：1米世界 = 125 mm屏幕物理长度；屏幕物理尺寸取`CGDisplayScreenSize`，
/// 无EDID时退回「屏幕宽度当作13.6英寸屏的2.317 m」（Q7）。
final class DisplayManager {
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
        displays = screens.map { screen in
            let id = Int(displayID(of: screen))
            return DisplayInfo(id: id, frame: screen.frame, region: DisplayRegion(id: id, frame: toWorld(screen.frame)))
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
    var regions: [DisplayRegion] { displays.map { $0.region } }
}
