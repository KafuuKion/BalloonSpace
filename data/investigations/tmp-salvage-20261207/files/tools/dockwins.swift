import CoreGraphics
import AppKit
let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
for w in list where (w[kCGWindowOwnerName as String] as? String) == "Dock" {
    let b = w[kCGWindowBounds as String] as? [String: Double] ?? [:]
    print("layer", w[kCGWindowLayer as String] ?? "-", "alpha", w[kCGWindowAlpha as String] ?? "-", "name", w[kCGWindowName as String] ?? "-",
          "bounds", Int(b["X"] ?? 0), Int(b["Y"] ?? 0), Int(b["Width"] ?? 0), Int(b["Height"] ?? 0))
}
for s in NSScreen.screens { print("screen", s.frame, "visible", s.visibleFrame) }
