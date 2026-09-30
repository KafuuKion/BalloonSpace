import AppKit
import CoreGraphics

print("screenCount=\(NSScreen.screens.count)")
for screen in NSScreen.screens {
    print("screen frame=\(screen.frame) visible=\(screen.visibleFrame)")
}
let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
print("onScreenWindowCount=\(windows.count)")
for info in windows where (info[kCGWindowOwnerName as String] as? String) == "Dock" {
    let id = (info[kCGWindowNumber as String] as? NSNumber)?.intValue ?? -1
    let layer = (info[kCGWindowLayer as String] as? NSNumber)?.intValue ?? -1
    let alpha = (info[kCGWindowAlpha as String] as? NSNumber)?.doubleValue ?? -1
    let name = info[kCGWindowName as String] as? String ?? "<nil>"
    let bounds = (info[kCGWindowBounds as String] as? [String: Any]).flatMap { CGRect(dictionaryRepresentation: $0 as CFDictionary) } ?? .null
    print("Dock id=\(id) layer=\(layer) alpha=\(alpha) name=\(name.debugDescription) bounds=\(bounds)")
}
