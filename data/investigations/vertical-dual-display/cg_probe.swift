import AppKit

// 只读探针：把 CGWindowListCopyWindowInfo 的 CG 坐标按产品的翻转公式换成 AppKit 全局点坐标，
// 再检查落在哪块屏上。产品公式：ak.minY = mainScreenTop - cg.maxY，x 不变。
// 不建任何窗口、不改任何状态。

let app = NSApplication.shared
app.setActivationPolicy(.prohibited)

func fmt(_ r: CGRect) -> String {
    String(format: "(%.0f, %.0f, %.0f×%.0f)", r.origin.x, r.origin.y, r.size.width, r.size.height)
}

let screens = NSScreen.screens
// 产品的 WindowTracker.mainScreenTopPoints：原点在 (0,0) 的那块 → 包含原点的那块 → 最高的那块
let mainScreenTop: CGFloat = {
    if let m = screens.first(where: { $0.frame.origin == .zero }) { return m.frame.maxY }
    if let c = screens.first(where: { $0.frame.contains(.zero) }) { return c.frame.maxY }
    return screens.map { $0.frame.maxY }.max() ?? 0
}()
print("mainScreenTop = \(mainScreenTop)")
for s in screens { print("  屏幕 AppKit frame = \(fmt(s.frame))") }
// 同一块屏在 CG 全局坐标里的矩形（CGDisplayBounds），用来核对翻转公式
for s in screens {
    let id = (s.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber).map { CGDirectDisplayID($0.uint32Value) } ?? CGMainDisplayID()
    let cg = CGDisplayBounds(id)
    let flipped = NSRect(x: cg.minX, y: mainScreenTop - cg.maxY, width: cg.width, height: cg.height)
    print("  id=\(id) CGDisplayBounds=\(fmt(cg))  翻转后=\(fmt(flipped))  AppKit frame=\(fmt(s.frame))  一致=\(flipped == s.frame)")
}

guard let raw = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else {
    print("拿不到窗口表"); exit(1)
}
var total = 0, onSomeScreen = 0, offAll = 0
var perScreen: [Int: Int] = [:]
print("")
print("窗口表（layer 0、尺寸 ≥ 48 的那些）：")
for info in raw {
    guard let layer = (info[kCGWindowLayer as String] as? NSNumber)?.intValue, layer == 0,
          let bd = info[kCGWindowBounds as String] as? [String: Any],
          let cg = CGRect(dictionaryRepresentation: bd as CFDictionary),
          cg.width >= 48, cg.height >= 48 else { continue }
    total += 1
    let owner = info[kCGWindowOwnerName as String] as? String ?? "?"
    let ak = NSRect(x: cg.minX, y: mainScreenTop - cg.maxY, width: cg.width, height: cg.height)
    var hit: [Int] = []
    for (i, s) in screens.enumerated() where s.frame.intersects(ak) { hit.append(i) }
    if hit.isEmpty { offAll += 1 } else { onSomeScreen += 1; for i in hit { perScreen[i, default: 0] += 1 } }
    if total <= 25 {
        print("  \(owner.padding(toLength: min(22, max(owner.count, 22)), withPad: " ", startingAt: 0)) CG=\(fmt(cg))  AppKit=\(fmt(ak))  落在屏=\(hit.isEmpty ? "无（异常）" : hit.map(String.init).joined(separator: ","))")
    }
}
print("")
print("合计 \(total) 个窗口：落在某块屏上 \(onSomeScreen)，一块都不落 \(offAll)")
for (i, n) in perScreen.sorted(by: { $0.key < $1.key }) { print("  屏 \(i) 上 \(n) 个") }
