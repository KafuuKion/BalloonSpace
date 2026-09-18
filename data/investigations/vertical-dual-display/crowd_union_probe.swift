import AppKit

// 只读探针（2026-09-18 收尾轮新增）：在 crowd_probe.swift 的基础上，对**同一份**真实窗口表
// 再算一遍「并集」面积，用来量化 `PhysicsWorld.windowLayerCrowding()` 里 `covered`
// 重叠重复计到底虚高了多少。不建窗口、不改任何状态。
//
// 为什么要单独一个：`crowd_probe.swift` 是当初定位问题时的原始记录，数字要能被逐字复核，
// 所以不在它上面改，另开一个只加一列。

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

let regionsAll = screens.map { world($0.frame) }
let regionMainOnly = [world(main.frame)]

func bounds(_ rs: [NSRect]) -> NSRect {
    var r = rs[0]
    for x in rs.dropFirst() { r = r.union(x) }
    return r
}

guard let raw = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else { exit(1) }
var windows: [NSRect] = []
var names: [String] = []
for info in raw {
    guard let layer = (info[kCGWindowLayer as String] as? NSNumber)?.intValue, layer == 0,
          let owner = info[kCGWindowOwnerName as String] as? String, owner != "BalloonSpace",
          let bd = info[kCGWindowBounds as String] as? [String: Any],
          let cg = CGRect(dictionaryRepresentation: bd as CFDictionary),
          cg.width >= 48, cg.height >= 48,
          (info[kCGWindowAlpha as String] as? NSNumber)?.doubleValue ?? 1 > 0.01 else { continue }
    let ak = NSRect(x: cg.minX, y: mainScreenTop - cg.maxY, width: cg.width, height: cg.height)
    windows.append(world(ak)); names.append(owner)
}

/// 矩形并集面积（扫描线，精确到浮点）：按所有矩形的 y 边界切成条带，
/// 每条带内把 x 区间合并再累加宽度乘条带高。
func unionArea(_ rects: [NSRect], clippedTo b: NSRect) -> Double {
    let rs = rects.compactMap { r -> NSRect? in
        let i = r.intersection(b)
        return (i.width > 0 && i.height > 0) ? i : nil
    }
    if rs.isEmpty { return 0 }
    var ys = Set<Double>()
    for r in rs { ys.insert(Double(r.minY)); ys.insert(Double(r.maxY)) }
    let sorted = ys.sorted()
    var total = 0.0
    for i in 0..<(sorted.count - 1) {
        let y0 = sorted[i], y1 = sorted[i + 1]
        let h = y1 - y0
        if h <= 0 { continue }
        var spans: [(Double, Double)] = []
        for r in rs where Double(r.minY) <= y0 && Double(r.maxY) >= y1 {
            spans.append((Double(r.minX), Double(r.maxX)))
        }
        if spans.isEmpty { continue }
        spans.sort { $0.0 < $1.0 }
        var width = 0.0
        var curStart = spans[0].0, curEnd = spans[0].1
        for s in spans.dropFirst() {
            if s.0 > curEnd { width += curEnd - curStart; curStart = s.0; curEnd = s.1 }
            else { curEnd = max(curEnd, s.1) }
        }
        width += curEnd - curStart
        total += width * h
    }
    return total
}

func report(_ label: String, _ regions: [NSRect]) {
    let b = bounds(regions)
    let regionArea = Double(b.width * b.height)
    var summed = 0.0
    for w in windows {
        let i = w.intersection(b)
        if i.width > 0 && i.height > 0 { summed += Double(i.width * i.height) }
    }
    let union = unionArea(windows, clippedTo: b)
    let standard = Double.pi / 4 * 0.3048 * 0.3048
    let needed = standard * 2.0
    func verdict(_ covered: Double) -> String {
        let free = max(regionArea - min(covered, regionArea), 0)
        if free <= 1e-9 { return "free = 0.0000 m² → crowding = ∞ → 拥挤成立" }
        return String(format: "free = %.4f m² → crowding = %.3f → %@", free, needed / free,
                      needed / free > 1.0 ? "拥挤成立" : "不拥挤")
    }
    print(String(format: "%@：外接矩形面积 %.4f m²", label, regionArea))
    print(String(format: "    重叠重复计 covered = %.4f m²（%.1f%%）  %@", summed, summed / regionArea * 100, verdict(summed)))
    print(String(format: "    并集      covered = %.4f m²（%.1f%%）  %@", union, union / regionArea * 100, verdict(union)))
    print(String(format: "    虚高倍数 = %.2f×", summed / max(union, 1e-12)))
}

print("窗口数（layer 0、≥48、非本应用）= \(windows.count)：\(names.joined(separator: "、"))")
print(String(format: "pointsPerMeter = %.4f，needed = 2 × 标准面积 = %.4f m²", ppm, Double.pi / 4 * 0.3048 * 0.3048 * 2))
print("")
report("仅主屏 开（allowedBounds = 主屏区域）", regionMainOnly)
print("")
report("仅主屏 关（allowedBounds = 两屏外接矩形）", regionsAll)
