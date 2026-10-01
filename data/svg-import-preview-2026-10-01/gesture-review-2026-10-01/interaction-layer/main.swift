import AppKit
import SwiftUI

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


struct ProbeFrameKey: PreferenceKey {
    static var defaultValue: [String: CGRect] = [:]
    static func reduce(value: inout [String: CGRect], nextValue: () -> [String: CGRect]) { value.merge(nextValue(), uniquingKeysWith: { _, b in b }) }
}
struct PlainDragControl: View {
    @State private var count = 0
    var body: some View {
        Rectangle().fill(Color.blue.opacity(0.2))
            .overlay(Text("Plain Rectangle Drag Control: \(count)").allowsHitTesting(false))
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { v in count += 1; record(["kind": "control_changed", "start": [v.startLocation.x, v.startLocation.y], "end": [v.location.x, v.location.y]]) }
                .onEnded { v in record(["kind": "control_ended", "start": [v.startLocation.x, v.startLocation.y], "end": [v.location.x, v.location.y]]) })
            .frame(height: 48)
            .background(GeometryReader { g in Color.clear.preference(key: ProbeFrameKey.self, value: ["control": g.frame(in: .named("probeHost"))]) })
    }
}
func hitRecord(_ event: NSEvent) -> [String: Any] {
    // NSView.hitTest expects the point in its superview coordinate system.
    let point = host.superview?.convert(event.locationInWindow, from: nil) ?? event.locationInWindow
    var view = host.hitTest(point)
    var chain: [[String: Any]] = []
    while let v = view {
        chain.append(["class": String(describing: type(of: v)), "frame": [v.frame.minX, v.frame.minY, v.frame.width, v.frame.height], "bounds": [v.bounds.minX, v.bounds.minY, v.bounds.width, v.bounds.height], "hidden": v.isHidden, "recognizers": v.gestureRecognizers.map { ["class": String(describing: type(of: $0)), "enabled": $0.isEnabled, "state": $0.state.rawValue] }])
        view = v.superview
    }
    return ["kind": "hit_test", "chain": chain, "window_key": window.isKeyWindow, "app_active": app.isActive, "first_responder": String(describing: window.firstResponder)]
}

struct ProbeView: View {
    @State private var current: CustomShapeImportOptions?
    var body: some View {
        VStack(spacing: 0) {
            PlainDragControl()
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
let menu = NSMenu()
let appMenu = NSMenu()
let appItem = NSMenuItem()
appItem.submenu = appMenu
menu.addItem(appItem)
appMenu.addItem(NSMenuItem(title: "Quit SVG Preview Test", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
app.mainMenu = menu
Localization.current = .zh
let window = NSWindow(contentRect: NSRect(x: 100, y: 130, width: 720, height: 660), styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
window.title = "BalloonSpace SVG Preview UI Test"
window.isReleasedWhenClosed = false
func makeHost() -> NSHostingView<AnyView> {
    let view = NSHostingView(rootView: AnyView(ProbeView().background(Color(nsColor: .windowBackgroundColor))
        .coordinateSpace(name: "probeHost")
        .onPreferenceChange(ProbeFrameKey.self) { frames in
            record(["kind": "frames", "frames": frames.mapValues { [ $0.minX, $0.minY, $0.width, $0.height ] }])
        }))
    view.sizingOptions = []
    view.autoresizingMask = [.width, .height]
    return view
}
var host = makeHost()
window.contentView = host
window.setContentSize(NSSize(width: 720, height: 660))
window.makeKeyAndOrderFront(nil)
app.activate(ignoringOtherApps: true)
let inputObserver = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .leftMouseUp, .leftMouseDragged]) { event in
    record(["kind": "observed_mouse", "type": event.type.rawValue, "window_point": [event.locationInWindow.x, event.locationInWindow.y], "host_point": [host.convert(event.locationInWindow, from: nil).x, host.convert(event.locationInWindow, from: nil).y]])
    if event.type == .leftMouseDown { record(hitRecord(event)) }
    return event
}
final class LanguageActions: NSObject {
    func select(_ language: AppLanguage) { Localization.current = language; host = makeHost(); window.contentView = host; record(["kind": "language", "language": language.rawValue]) }
    @objc func chinese(_ sender: Any?) { select(.zh) }
    @objc func english(_ sender: Any?) { select(.en) }
    @objc func japanese(_ sender: Any?) { select(.ja) }
}
let languageActions = LanguageActions()
let languageMenu = NSMenu()
let languageItem = NSMenuItem(title: "Test Language", action: nil, keyEquivalent: "")
languageItem.submenu = languageMenu
menu.addItem(languageItem)
for (title, selector) in [("Chinese", #selector(LanguageActions.chinese(_:))), ("English", #selector(LanguageActions.english(_:))), ("Japanese", #selector(LanguageActions.japanese(_:)))] {
    let item = NSMenuItem(title: title, action: selector, keyEquivalent: ""); item.target = languageActions; languageMenu.addItem(item)
}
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
func element(named name: String, in object: Any, depth: Int = 0) -> NSAccessibilityProtocol? {
    guard depth < 20, let item = object as? NSAccessibilityProtocol else { return nil }
    if item.accessibilityLabel() == name || item.accessibilityTitle() == name { return item }
    for child in item.accessibilityChildren() ?? [] { if let match = element(named: name, in: child, depth: depth + 1) { return match } }
    return nil
}
func sendMouse(_ type: NSEvent.EventType, point: CGPoint, number: Int) {
    let event = NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil, eventNumber: number, clickCount: 1, pressure: type == .leftMouseUp ? 0 : 1)!
    app.sendEvent(event)
}
var lastCommand = -1
let timer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { _ in
    let url = evidence.appendingPathComponent("command.json")
    guard let data = try? Data(contentsOf: url), let input = try? JSONSerialization.jsonObject(with: data) as? [String: Any], let serial = input["serial"] as? Int, serial != lastCommand else { return }
    lastCommand = serial
    let action = input["action"] as! String
    switch action {
    case "capture": capture(input["name"] as! String)
    case "press":
        let label = input["label"] as! String
        record(["kind": "press", "label": label, "performed": element(named: label, in: host)?.accessibilityPerformPress() ?? false])
    case "slider":
        let rows = host.accessibilityChildren() ?? []
        func setSlider(_ objects: [Any], depth: Int = 0) -> Bool {
            guard depth < 20 else { return false }
            for object in objects {
                guard let item = object as? NSAccessibilityProtocol else { continue }
                if item.accessibilityRole() == .slider { item.setAccessibilityValue(NSNumber(value: input["value"] as! Double)); return true }
                if setSlider(item.accessibilityChildren() ?? [], depth: depth + 1) { return true }
            }
            return false
        }
        record(["kind": "slider", "performed": setSlider(rows), "value": input["value"]!])
    case "mouse":
        let start = input["start"] as! [Double], end = input["end"] as! [Double]
        let a = CGPoint(x: start[0], y: start[1]), b = CGPoint(x: end[0], y: end[1])
        sendMouse(.leftMouseDown, point: a, number: serial * 10)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { sendMouse(.leftMouseDragged, point: b, number: serial * 10 + 1) }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { sendMouse(.leftMouseUp, point: b, number: serial * 10 + 2) }
        record(["kind": "mouse", "start": start, "end": end])
    case "resize":
        let size = input["size"] as! [Double]; window.setContentSize(NSSize(width: size[0], height: size[1])); record(["kind": "resize", "size": size])
    case "language":
        Localization.current = AppLanguage(rawValue: input["language"] as! String)!
        host = makeHost(); window.contentView = host
        record(["kind": "language", "language": input["language"]!])
    case "quit": record(["kind": "command_exit"]); app.terminate(nil)
    default: record(["kind": "unknown_command", "action": action])
    }
}
DispatchQueue.main.asyncAfter(deadline: .now() + 300) { capture("final"); record(["kind": "automatic_exit"]); app.terminate(nil) }
record(["kind": "started", "pid": ProcessInfo.processInfo.processIdentifier, "source": inputURL.path, "physics_world_started": false, "user_storage_accessed": false])
app.run()
