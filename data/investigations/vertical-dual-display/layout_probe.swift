import AppKit

// 只读探针：枚举 NSScreen.screens，并实测 NSWindow(contentRect:…screen:) 的落点。
// 不 orderFront、不 activate、activationPolicy 设为 .prohibited（不进 Dock、不抢焦点）。

let app = NSApplication.shared
app.setActivationPolicy(.prohibited)

func fmt(_ r: NSRect) -> String {
    String(format: "(%.1f, %.1f, %.1f×%.1f)", r.origin.x, r.origin.y, r.size.width, r.size.height)
}

func displayID(of screen: NSScreen) -> CGDirectDisplayID {
    (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)
        .map { CGDirectDisplayID($0.uint32Value) } ?? CGMainDisplayID()
}

let screens = NSScreen.screens
print("屏幕数 = \(screens.count)")
print("")
for (i, s) in screens.enumerated() {
    let id = displayID(of: s)
    let phys = CGDisplayScreenSize(id)
    print("[\(i)] displayID=\(id) isMain=\(s.frame.origin == .zero)")
    print("    frame        = \(fmt(s.frame))")
    print("    visibleFrame = \(fmt(s.visibleFrame))")
    print("    backingScale = \(s.backingScaleFactor)")
    print("    物理尺寸(mm)  = \(phys.width) × \(phys.height)")
    print("    maximumExtendedDynamicRangeColorComponentValue = \(s.maximumExtendedDynamicRangeColorComponentValue)")
    print("    maximumPotentialEDRColorComponentValue = \(s.maximumPotentialExtendedDynamicRangeColorComponentValue)")
}

// pointsPerMeter：与 DisplayManager.pointsPerMeter 同一算法（主屏物理宽度）
let main = screens.first(where: { $0.frame.origin == .zero }) ?? screens[0]
let mainPhysMM = Double(CGDisplayScreenSize(displayID(of: main)).width)
let displayScale = 1.0 / 8.0
let ppm: Double = mainPhysMM > 0 ? (Double(main.frame.width) / mainPhysMM) * displayScale * 1000.0
                                 : Double(main.frame.width) / 2.317
print("")
print("displayScale = \(displayScale)  主屏物理宽 = \(mainPhysMM) mm")
print(String(format: "pointsPerMeter = %.4f", ppm))
for s in screens {
    let f = s.frame
    print(String(format: "  区域(米) id=%d  x=%.4f y=%.4f w=%.4f h=%.4f",
                 Int(displayID(of: s)), Double(f.minX)/ppm, Double(f.minY)/ppm,
                 Double(f.width)/ppm, Double(f.height)/ppm))
}

// 实测 NSWindow 初始化落点。三种写法各建一个不可见窗口（defer: true，绝不 orderFront）。
final class Silent: NSWindow {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

print("")
print("=== NSWindow 落点实测（defer: true，未 orderFront）===")
for (i, s) in screens.enumerated() {
    print("[\(i)] 屏幕 frame = \(fmt(s.frame))")

    // 甲：现状写法 —— 全局 frame 当 contentRect，带 screen:
    let a = Silent(contentRect: s.frame, styleMask: [.borderless], backing: .buffered, defer: true, screen: s)
    print("    甲 contentRect=全局frame, screen: s   -> frame = \(fmt(a.frame))")

    // 乙：屏内坐标当 contentRect，带 screen:
    let local = NSRect(origin: .zero, size: s.frame.size)
    let b = Silent(contentRect: local, styleMask: [.borderless], backing: .buffered, defer: true, screen: s)
    print("    乙 contentRect=屏内(0,0,size), screen: s -> frame = \(fmt(b.frame))")

    // 丙：不带 screen:（screen 为 nil，按零屏解释）
    let c = Silent(contentRect: s.frame, styleMask: [.borderless], backing: .buffered, defer: true, screen: nil)
    print("    丙 contentRect=全局frame, screen: nil  -> frame = \(fmt(c.frame))")

    // 丁：丙之后再 setFrame(display:false)
    let d = Silent(contentRect: s.frame, styleMask: [.borderless], backing: .buffered, defer: true, screen: nil)
    d.setFrame(s.frame, display: false)
    print("    丁 丙 + setFrame(frame, display:false) -> frame = \(fmt(d.frame))")

    // 戊：甲之后再 setFrame(display:false)
    let e = Silent(contentRect: s.frame, styleMask: [.borderless], backing: .buffered, defer: true, screen: s)
    e.setFrame(s.frame, display: false)
    print("    戊 甲 + setFrame(frame, display:false) -> frame = \(fmt(e.frame))")

    // 己：甲 + 关掉 constrain 后 setFrame
    let g = Silent(contentRect: s.frame, styleMask: [.borderless], backing: .buffered, defer: true, screen: s)
    g.setFrameOrigin(s.frame.origin)
    print("    己 甲 + setFrameOrigin(origin)         -> frame = \(fmt(g.frame))")

    _ = (a, b, c, d, e, g)
}
print("")
print("探针结束（未显示任何窗口）")
