import AppKit
import SwiftUI
import BalloonCore

let fixtureRoot = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
let privateRoot = fixtureRoot.appendingPathComponent("runtime", isDirectory: true)
let eventURL = privateRoot.appendingPathComponent("native-events.jsonl")
try FileManager.default.createDirectory(at: privateRoot, withIntermediateDirectories: true)
func event(_ kind: String, _ details: [String: Any] = [:]) {
    var object = details
    object["event"] = kind
    object["pid"] = ProcessInfo.processInfo.processIdentifier
    object["timestamp"] = ISO8601DateFormatter().string(from: Date())
    let bytes = try! JSONSerialization.data(withJSONObject: object, options: [.sortedKeys]) + Data([10])
    if !FileManager.default.fileExists(atPath: eventURL.path) { FileManager.default.createFile(atPath: eventURL.path, contents: nil) }
    let handle = try! FileHandle(forWritingTo: eventURL)
    try! handle.seekToEnd(); try! handle.write(contentsOf: bytes); try! handle.close()
}
func synchronizeRenderer(_ settings: AppSettings) {
    BalloonRenderer.patternCurvature = Float(settings.patternCurvature)
    BalloonRenderer.overlayInkCoverage = Float(settings.overlayInkCoverage)
    BalloonRenderer.overlayStretchFade = Float(settings.overlayStretchFade)
    OverlayResolver.defaultMaxLayers = settings.maxOverlayLayers
}
func seed(_ store: SettingsStore) throws {
    guard store.settings.patternImages.isEmpty else { return }
    let context = CGContext(data: nil, width: 96, height: 96, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    context.setFillColor(CGColor(red: 1, green: 0.15, blue: 0.1, alpha: 1))
    context.fillEllipse(in: CGRect(x: 8, y: 8, width: 80, height: 80))
    context.setFillColor(CGColor(red: 1, green: 0.9, blue: 0.1, alpha: 1))
    context.fill(CGRect(x: 40, y: 20, width: 16, height: 56))
    let source = privateRoot.appendingPathComponent("synthetic-pattern.png")
    try NSBitmapImageRep(cgImage: context.makeImage()!).representation(using: .png, properties: [:])!.write(to: source)
    guard case let .imported(image) = PatternImageLibrary.importImage(from: source, name: "隔离检查图案", existing: []) else { fatalError("synthetic import failed") }
    store.update { settings in
        settings.language = .zh
        settings.patternImages = [image]
        for shape in BalloonShape.allCases {
            settings.shapeOverlays[shape.rawValue] = ShapeOverlayConfig(enabled: true, slots: [OverlaySlot(name: "图层1", imageID: image.id), OverlaySlot(name: "图层2", imageID: image.id, anchorU: 0.65, anchorV: 0.45, halfWidth: 0.18, rotationDegrees: 24)])
        }
    }
    event("seeded", ["patterns": PatternImageLibrary.directory.path])
}
let store = SettingsStore(directory: privateRoot)
try seed(store)
let persistenceDeadline = Date().addingTimeInterval(5)
while Date() < persistenceDeadline {
    if let saved = try? Data(contentsOf: privateRoot.appendingPathComponent("settings.json")), let decoded = try? JSONDecoder().decode(AppSettings.self, from: saved), decoded == store.settings { break }
    Thread.sleep(forTimeInterval: 0.02)
}
precondition(SettingsStore(directory: privateRoot).settings == store.settings, "Private seed persistence failed")
if CommandLine.arguments.contains("--storage-check") {
    // Headless storage only. No NSApplication, window, renderer or physics is initialized.
    let deadline = Date().addingTimeInterval(5)
    while !FileManager.default.fileExists(atPath: privateRoot.appendingPathComponent("settings.json").path) && Date() < deadline { Thread.sleep(forTimeInterval: 0.02) }
    let reloaded = SettingsStore(directory: privateRoot)
    precondition(reloaded.settings == store.settings)
    precondition(PatternImageLibrary.directory.path.hasPrefix(privateRoot.path + "/"))
    event("storage-check-passed", ["settings": privateRoot.appendingPathComponent("settings.json").path])
    exit(0)
}
final class FixtureDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    var window: NSWindow!
    var model: SettingsModel!
    var observation: NSObjectProtocol?
    func applicationDidFinishLaunching(_ notification: Notification) {
        event("started", ["private_root": privateRoot.path])
        Localization.current = .zh
        observation = NotificationCenter.default.addObserver(forName: SettingsStore.didChange, object: nil, queue: .main) { [weak self] _ in
            guard let self else { return }
            synchronizeRenderer(self.model.settings)
            event("settings-changed", ["shape_overlays": try! String(data: JSONEncoder().encode(self.model.settings.shapeOverlays), encoding: .utf8)!])
        }
        let menu = NSMenu(); let entry = NSMenuItem(); let appMenu = NSMenu()
        appMenu.addItem(withTitle: "保存并重开图案页", action: #selector(reopen), keyEquivalent: "r").target = self
        appMenu.addItem(withTitle: "退出检查", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        entry.submenu = appMenu; menu.addItem(entry); NSApp.mainMenu = menu
        window = NSWindow(contentRect: NSRect(x: 120, y: 120, width: 960, height: 740), styleMask: [.titled, .closable, .resizable, .miniaturizable], backing: .buffered, defer: false)
        window.title = "图案配置组件检查v8（隔离数据）"; window.delegate = self
        window.minSize = NSSize(width: 640, height: 560)
        loadPage()
        window.makeKeyAndOrderFront(nil); NSApp.activate(ignoringOtherApps: true)
        Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { _ in
            if FileManager.default.fileExists(atPath: privateRoot.appendingPathComponent("stop").path) { event("stop-requested"); NSApp.terminate(nil) }
        }
        Timer.scheduledTimer(withTimeInterval: 240, repeats: false) { _ in event("timeout"); NSApp.terminate(nil) }
    }
    func loadPage() {
        model = SettingsModel(store: SettingsStore(directory: privateRoot))
        let meshRoot = fixtureRoot.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Resources/meshes")
        for shape in BalloonShape.allCases {
            if let data = try? Data(contentsOf: meshRoot.appendingPathComponent(shape.rawValue + ".balloonmesh")), let asset = try? BalloonMeshAsset.load(data) { model.meshAssets[shape.rawValue] = asset }
        }
        synchronizeRenderer(model.settings)
        window.contentView = NSHostingView(rootView: PatternSettingsTab(model: model))
        event("page-opened", ["asset_count": model.meshAssets.count])
    }
    @objc func reopen() {
        window.makeFirstResponder(nil)
        event("reopen-requested")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { self.loadPage(); event("reopened-from-disk") }
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
    func applicationWillTerminate(_ notification: Notification) { event("exiting") }
}
let app = NSApplication.shared
let delegate = FixtureDelegate(); app.delegate = delegate
app.setActivationPolicy(.regular); app.run()
