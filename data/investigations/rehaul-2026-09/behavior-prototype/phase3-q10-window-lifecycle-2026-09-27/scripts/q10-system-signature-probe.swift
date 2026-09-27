import AppKit
import ApplicationServices
import CoreGraphics
import Foundation

/// One-shot public CoreGraphics signature for a window this process owns.
/// It does not switch Spaces and does not read other applications' window titles.
let app = NSApplication.shared
app.setActivationPolicy(.accessory)

func describe(_ label: String, id: CGWindowID) {
    let all = CGWindowListCopyWindowInfo([.optionAll, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
    let onScreen = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
    let mineAll = all.filter { ($0[kCGWindowNumber as String] as? NSNumber)?.uint32Value == id }
    let mineOn = onScreen.filter { ($0[kCGWindowNumber as String] as? NSNumber)?.uint32Value == id }
    print("=== \(label) id=\(id) optionAllCount=\(mineAll.count) onScreenCount=\(mineOn.count)")
    if mineAll.isEmpty {
        print("  absent from optionAll")
        return
    }
    for (index, info) in mineAll.enumerated() {
        let bounds: String
        if let dictionary = info[kCGWindowBounds as String] as? [String: Any],
           let rect = CGRect(dictionaryRepresentation: dictionary as CFDictionary) {
            bounds = "\(rect)"
        } else {
            bounds = "nil"
        }
        let onscreen = info[kCGWindowIsOnscreen as String].map { "\($0)" } ?? "absent"
        print("  entry \(index) alpha=\(info[kCGWindowAlpha as String] ?? "nil") onscreenKey=\(onscreen) bounds=\(bounds) layer=\(info[kCGWindowLayer as String] ?? "nil") store=\(info[kCGWindowStoreType as String] ?? "nil") memory=\(info[kCGWindowMemoryUsage as String] ?? "nil")")
        print("  keys=\(info.keys.sorted().joined(separator: ","))")
    }
}

var window: NSWindow? = NSWindow(contentRect: NSRect(x: 240, y: 180, width: 420, height: 280),
                                 styleMask: [.titled, .closable, .miniaturizable],
                                 backing: .buffered, defer: false)
window?.title = "BalloonSpaceQ10Probe"
window?.isReleasedWhenClosed = false
window?.orderFrontRegardless()
let id = CGWindowID(bitPattern: Int32(window?.windowNumber ?? 0))
RunLoop.current.run(until: Date().addingTimeInterval(0.4))
describe("shown", id: id)
print("AX trusted=\(AXIsProcessTrusted())")

window?.miniaturize(nil)
RunLoop.current.run(until: Date().addingTimeInterval(0.8))
print("isMiniaturized=\(window?.isMiniaturized == true)")
describe("minimized", id: id)

window?.deminiaturize(nil)
RunLoop.current.run(until: Date().addingTimeInterval(0.6))
print("isMiniaturizedAfterRestore=\(window?.isMiniaturized == true)")
describe("deminiaturized", id: id)

window?.orderOut(nil)
RunLoop.current.run(until: Date().addingTimeInterval(0.4))
describe("orderedOut", id: id)

window?.orderFrontRegardless()
RunLoop.current.run(until: Date().addingTimeInterval(0.2))
window?.isReleasedWhenClosed = true
window?.close()
window = nil
autoreleasepool { }
var destroyed = false
let started = Date()
while Date().timeIntervalSince(started) < 5.0 {
    let all = CGWindowListCopyWindowInfo([.optionAll, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
    let present = all.contains { ($0[kCGWindowNumber as String] as? NSNumber)?.uint32Value == id }
    let owned = NSApplication.shared.windows.contains { CGWindowID(bitPattern: Int32($0.windowNumber)) == id }
    if !present {
        print(String(format: "released close absent from optionAll after %.3fs appKitStillOwns=%@", Date().timeIntervalSince(started), owned ? "true" : "false"))
        destroyed = true
        break
    }
    if Date().timeIntervalSince(started) < 0.05 || abs(Date().timeIntervalSince(started) - 1) < 0.03 || abs(Date().timeIntervalSince(started) - 5) < 0.03 {
        print(String(format: "t=%.3fs still in optionAll appKitStillOwns=%@", Date().timeIntervalSince(started), owned ? "true" : "false"))
    }
    RunLoop.current.run(until: Date().addingTimeInterval(0.05))
}
if !destroyed { print("released close still in optionAll after 5.0s") }
describe("releasedClose", id: id)

let sessionAll = CGWindowListCopyWindowInfo([.optionAll, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
let sessionOn = Set((CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []).compactMap {
    ($0[kCGWindowNumber as String] as? NSNumber)?.intValue
})
var workspaceCount = 0
var offscreenLayer0 = 0
var onscreenKeyOnOffscreenLayer0 = 0
var keyUnion = Set<String>()
for info in sessionAll {
    keyUnion.formUnion(info.keys)
    if info["kCGWindowWorkspace"] != nil { workspaceCount += 1 }
    let number = (info[kCGWindowNumber as String] as? NSNumber)?.intValue ?? -1
    let layer = (info[kCGWindowLayer as String] as? NSNumber)?.intValue ?? -1
    if layer == 0 && !sessionOn.contains(number) {
        offscreenLayer0 += 1
        if info[kCGWindowIsOnscreen as String] != nil { onscreenKeyOnOffscreenLayer0 += 1 }
    }
}
print("session optionAll=\(sessionAll.count) layer0Offscreen=\(offscreenLayer0) offscreenLayer0WithOnscreenKey=\(onscreenKeyOnOffscreenLayer0) workspaceKeyPresent=\(workspaceCount)")
print("session key union=\(keyUnion.sorted().joined(separator: ","))")
