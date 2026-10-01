import AppKit
import SwiftUI
@testable import BalloonSpace

let evidence = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
let inputURL = URL(fileURLWithPath: CommandLine.arguments[2])
try FileManager.default.createDirectory(at: evidence, withIntermediateDirectories: true)
let document = try CustomShapeImportPreviewDocument.read(fileURL: inputURL)
func record(_ value: [String: Any]) {
    let data = try! JSONSerialization.data(withJSONObject: value, options: [.sortedKeys])
    let url = evidence.appendingPathComponent("events.ndjson")
    if !FileManager.default.fileExists(atPath: url.path) { FileManager.default.createFile(atPath: url.path, contents: nil) }
    let handle = try! FileHandle(forWritingTo: url)
    try! handle.seekToEnd(); try! handle.write(contentsOf: data + Data([10])); try! handle.close()
}
func optionsRecord(_ options: CustomShapeImportOptions?) -> [String: Any] {
    guard let options else { return ["valid": false] }
    let data = try! JSONEncoder().encode(options)
    return ["valid": true, "options": try! JSONSerialization.jsonObject(with: data)]
}

struct ProbeView: View {
    @State private var current: CustomShapeImportOptions?
    var body: some View {
        VStack(spacing: 0) {
            try! CustomShapeImportPreviewView(document: document) { options in current = options; record(["kind": "options", "state": optionsRecord(options)]) }
            HStack {
                Text(current == nil ? "Draft selection incomplete" : "Draft selection ready").font(.caption)
                Spacer()
                Button("Save Test Draft") {
                    let store = CustomShapeStore(root: evidence.appendingPathComponent("draft-library"))
                    let saved = try! store.save(id: CustomShapeID(), expectedRevision: nil, displayName: "UI Test Draft", originalFilename: document.originalFilename, sourceSVG: document.sourceSVG, options: current!)
                    record(["kind": "draft_saved", "record": try! JSONSerialization.jsonObject(with: JSONEncoder().encode(saved))])
                }.disabled(current == nil)
            }.padding(12)
        }
    }
}

func tree(_ object: Any, depth: Int = 0) -> [[String: Any]] {
    guard depth < 20, let element = object as? NSAccessibilityProtocol else { return [] }
    let rect = element.accessibilityFrame()
    var rows: [[String: Any]] = [["depth": depth, "role": element.accessibilityRole()?.rawValue ?? "", "label": element.accessibilityLabel() ?? "", "title": element.accessibilityTitle() ?? "", "frame": [rect.minX, rect.minY, rect.width, rect.height], "enabled": element.isAccessibilityEnabled()]]
    for child in element.accessibilityChildren() ?? [] { rows += tree(child, depth: depth + 1) }
    return rows
}

let app = NSApplication.shared
app.setActivationPolicy(.regular)
Localization.current = .zh
let window = NSWindow(contentRect: NSRect(x: 100, y: 130, width: 720, height: 660), styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
window.title = "BalloonSpace SVG Preview UI Test"
window.isReleasedWhenClosed = false
let host = NSHostingView(rootView: ProbeView())
window.contentView = host
window.makeKeyAndOrderFront(nil)
app.activate(ignoringOtherApps: true)
func capture(_ name: String) {
    host.layoutSubtreeIfNeeded(); host.displayIfNeeded()
    if let bitmap = host.bitmapImageRepForCachingDisplay(in: host.bounds) {
        host.cacheDisplay(in: host.bounds, to: bitmap)
        if let data = bitmap.representation(using: .png, properties: [:]) { try! data.write(to: evidence.appendingPathComponent(name + ".png")) }
    }
    let dump = tree(host)
    try! JSONSerialization.data(withJSONObject: dump, options: [.prettyPrinted, .sortedKeys]).write(to: evidence.appendingPathComponent(name + "-ax.json"))
    record(["kind": "capture", "name": name, "bounds": [host.bounds.width, host.bounds.height], "ax_nodes": dump.count])
}
DispatchQueue.main.asyncAfter(deadline: .now() + 2) { capture("initial-zh") }
DispatchQueue.main.asyncAfter(deadline: .now() + 180) { capture("final"); record(["kind": "automatic_exit"]); app.terminate(nil) }
record(["kind": "started", "pid": ProcessInfo.processInfo.processIdentifier, "source": inputURL.path, "physics_world_started": false, "user_storage_accessed": false])
app.run()
