import AppKit
import CoreGraphics
let pid = Int32(CommandLine.arguments[1])!
let entries = CGWindowListCopyWindowInfo([.optionAll, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
let owned = entries.filter { ($0[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value == pid }
let fields: [String] = [kCGWindowNumber as String, kCGWindowLayer as String, kCGWindowBounds as String, kCGWindowIsOnscreen as String, kCGWindowAlpha as String]
let windows = owned.map { item in Dictionary(uniqueKeysWithValues: fields.compactMap { key in item[key].map { (key, $0) } }) }
func rect(_ r: NSRect) -> [String: Double] { ["x": r.minX, "y": r.minY, "width": r.width, "height": r.height] }
let screens: [[String: Any]] = NSScreen.screens.map { screen in ["frame": rect(screen.frame), "auxiliaryTopLeftArea": screen.auxiliaryTopLeftArea.map(rect) as Any, "auxiliaryTopRightArea": screen.auxiliaryTopRightArea.map(rect) as Any] }
let output: [String: Any] = ["ownedPID": pid, "windows": windows, "screens": screens]
let data = try JSONSerialization.data(withJSONObject: output, options: [.prettyPrinted, .sortedKeys])
print(String(decoding: data, as: UTF8.self))
