import AppKit
import CoreGraphics
import Foundation

// Read-only diagnostic. No window ordering, mouse events or preference writes.
let applications = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock")
let dockPIDs = Set(applications.map(\.processIdentifier))
let all = CGWindowListCopyWindowInfo(.optionAll, kCGNullWindowID) as? [[String: Any]] ?? []
let visible = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
let visibleIDs = Set(visible.compactMap { ($0[kCGWindowNumber as String] as? NSNumber)?.intValue })
let windows = all.filter { info in
    let pid = (info[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value ?? -1
    return dockPIDs.contains(pid) || info[kCGWindowOwnerName as String] as? String == "Dock"
}.map { info -> [String: Any] in
    let pid = (info[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value ?? -1
    let id = (info[kCGWindowNumber as String] as? NSNumber)?.intValue ?? -1
    let bundle = NSRunningApplication(processIdentifier: pid)?.bundleIdentifier
    return ["raw": info, "bundleIdentifier": bundle ?? NSNull(), "inOnScreenList": visibleIDs.contains(id)]
}
let prefs = UserDefaults.standard.persistentDomain(forName: "com.apple.dock") ?? [:]
let screens = NSScreen.screens.map { screen -> [String: Any] in
    let f = screen.frame
    let v = screen.visibleFrame
    return ["displayID": screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] ?? NSNull(), "frame": ["x": f.minX, "y": f.minY, "width": f.width, "height": f.height], "visibleFrame": ["x": v.minX, "y": v.minY, "width": v.width, "height": v.height], "backingScale": screen.backingScaleFactor]
}
let record: [String: Any] = ["utc": ISO8601DateFormatter().string(from: Date()), "readOnly": true, "dockProcesses": applications.map { ["pid": $0.processIdentifier, "bundleIdentifier": $0.bundleIdentifier ?? "", "name": $0.localizedName ?? ""] }, "dockPreferences": ["orientation": prefs["orientation"] ?? NSNull(), "autohide": prefs["autohide"] ?? NSNull()], "screens": screens, "windows": windows]
let output = try JSONSerialization.data(withJSONObject: record, options: [.prettyPrinted, .sortedKeys])
FileHandle.standardOutput.write(output)
FileHandle.standardOutput.write(Data([10]))
