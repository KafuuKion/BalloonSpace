import AppKit

// 只读探针：用需求方桌面上**当前真实的**窗口表，按 PhysicsWorld.windowLayerCrowding 的口径
// 算「仅主屏开」与「仅主屏关」两种情形下的可用面积。不建窗口、不改任何状态。

let app = NSApplication.shared
app.setActivationPolicy(.prohibited)

let screens = NSScreen.screens
let mainScreenTop = screens.first(where: { $0.frame.origin == .zero })?.frame.maxY ?? 0
func did(_ s: NSScreen) -> CGDirectDisplayID {
    (s.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber).map { CGDirectDisplayID($0.uint32Value) } ?? CGMainDisplayID()
}
let main = screens.first(where: { $0.frame.origin == .zero })!
let ppm = (Double(main.frame.width) / Double(CGDisplayScreenSize(did(main)).width)) * 0.125 * 1000.0

func world(_ r: NSRect) -> NSRect {
    NSRect(x: Double(r.minX) / ppm, y: Double(r.minY) / ppm, width: Double(r.width) / ppm, height: Double(r.height) / ppm)
}

// 允许区域（米）
let regionsAll = screens.map { world($0.frame) }
let regionMainOnly = [world(main.frame)]

func bounds(_ rs: [NSRect]) -> NSRect {
    var r = rs[0]
    for x in rs.dropFirst() { r = r.union(x) }
    return r
}

guard let raw = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else { exit(1) }
var windows: [NSRect] = []   // 世界坐标（米）
var names: [String] = []
for info in raw {
    guard let layer = (info[kCGWindowLayer as String] as? NSNumber)?.intValue, layer == 0,
          let owner = info[kCGWindowOwnerName as String] as? String, owner != "BalloonSpace",
          let bd = info[kCGWindowBounds as String] as? [String: Any],
          let cg = CGRect(dictionaryRepresentation: bd as CFDictionary),
          cg.width >= 48, cg.height >= 48,
          (info[kCGWindowAlpha as String] as? NSNumber)?.doubleValue ?? 1 > 0.01 else { continue }
    // 全屏窗口默认被过滤掉（filter.fullScreenWindows 默认关？这里两种都算一遍，先不过滤）
    let ak = NSRect(x: cg.minX, y: mainScreenTop - cg.maxY, width: cg.width, height: cg.height)
    windows.append(world(ak)); names.append(owner)
}

func report(_ label: String, _ regions: [NSRect]) {
    let b = bounds(regions)
    let regionArea = Double(b.width * b.height)
    var covered = 0.0
    for w in windows {
        let x0 = max(w.minX, b.minX), x1 = min(w.maxX, b.maxX)
        let y0 = max(w.minY, b.minY), y1 = min(w.maxY, b.maxY)
        if x1 > x0 && y1 > y0 { covered += Double((x1 - x0) * (y1 - y0)) }
    }
    let free = max(regionArea - min(covered, regionArea), 0)
    print(String(format: "%@：外接矩形 %.4f × %.4f m，面积 %.4f m²；窗口覆盖（重叠重复计）%.4f m²（覆盖率 %.1f%%）；可用面积 free = %.4f m²",
                 label, Double(b.width), Double(b.height), regionArea, covered, covered / regionArea * 100, free))
    // 一只标准12英寸气球：主体直径 0.3048 m，标准面积约 π/4·d²
    let standard = Double.pi / 4 * 0.3048 * 0.3048
    let needed = standard * 2.0   // crowdingSafetyFactor = 2.0
    print(String(format: "    needed = 2 × 标准面积 %.4f = %.4f m²  →  crowding = %@  →  %@",
                 standard, needed,
                 free <= 1e-9 ? "∞" : String(format: "%.3f", needed / free),
                 (free <= 1e-9 || needed / free > 1.0) ? "**拥挤成立：全部气球无条件退避到后方层**" : "不拥挤"))
}

print("窗口数（layer 0、≥48、非本应用）= \(windows.count)：\(names.joined(separator: "、"))")
print(String(format: "pointsPerMeter = %.4f", ppm))
print("")
report("仅主屏 开（allowedBounds = 主屏区域）", regionMainOnly)
print("")
report("仅主屏 关（allowedBounds = 两屏外接矩形）", regionsAll)
