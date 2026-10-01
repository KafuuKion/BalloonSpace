import AppKit
import SwiftUI
import Foundation
import Darwin

let fixtureDirectory = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
let runDirectory: URL = {
    if let supplied = ProcessInfo.processInfo.environment["BALLOON_DRAFT_FIXTURE_RUN_DIR"], !supplied.isEmpty {
        return URL(fileURLWithPath: supplied, isDirectory: true)
    }
    return fixtureDirectory.appendingPathComponent("runs/standalone-\(UUID().uuidString)", isDirectory: true)
}()
let storeRoot = runDirectory.appendingPathComponent("custom-shapes", isDirectory: true)
let eventURL = runDirectory.appendingPathComponent("native-events.jsonl")
let sampleSVG = fixtureDirectory.appendingPathComponent("fixture-shape.svg")
setenv("BALLOON_DRAFT_FIXTURE_RUN_DIR", runDirectory.path, 1)
try FileManager.default.createDirectory(at: runDirectory, withIntermediateDirectories: true)

func recordEvent(_ name: String, _ details: [String: Any] = [:]) {
    var row = details
    row["event"] = name
    row["pid"] = ProcessInfo.processInfo.processIdentifier
    row["timestamp"] = ISO8601DateFormatter().string(from: Date())
    guard let bytes = try? JSONSerialization.data(withJSONObject: row, options: [.sortedKeys]) + Data([10]) else { return }
    if !FileManager.default.fileExists(atPath: eventURL.path) {
        FileManager.default.createFile(atPath: eventURL.path, contents: nil)
    }
    guard let handle = try? FileHandle(forWritingTo: eventURL) else { return }
    try? handle.seekToEnd()
    try? handle.write(contentsOf: bytes)
    try? handle.close()
}

/// A deliberately damaged source row proves the real library keeps unreadable drafts visible.
func seedUnreadableRow() throws {
    let store = CustomShapeStore(root: storeRoot)
    let record = try store.save(id: CustomShapeID(), expectedRevision: nil,
                                displayName: "坏源文件样例", originalFilename: "broken.svg",
                                sourceSVG: Data("<svg/>".utf8), options: CustomShapeImportOptions())
    let revision = storeRoot
        .appendingPathComponent(record.id.uuid.uuidString.lowercased(), isDirectory: true)
        .appendingPathComponent("revisions", isDirectory: true)
        .appendingPathComponent(record.revision.uuidString.lowercased(), isDirectory: true)
    try Data("deliberately damaged fixture source".utf8).write(to: revision.appendingPathComponent("source.svg"))
}

try seedUnreadableRow()

@MainActor
final class FixtureDelegate: NSObject, NSApplicationDelegate {
    private var library: CustomShapeDraftLibraryController!

    func applicationDidFinishLaunching(_ notification: Notification) {
        Localization.current = .zh
        let menuBar = NSMenu()
        let rootItem = NSMenuItem()
        let appMenu = NSMenu()
        appMenu.addItem(languageItem("中文", #selector(setChinese)))
        appMenu.addItem(languageItem("English", #selector(setEnglish)))
        appMenu.addItem(languageItem("日本語", #selector(setJapanese)))
        appMenu.addItem(languageItem("显示草稿列表", #selector(showLibrary)))
        appMenu.addItem(NSMenuItem.separator())
        let quitItem = appMenu.addItem(withTitle: "结束检查", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        quitItem.target = NSApp
        rootItem.submenu = appMenu
        rootItem.title = "草稿检查夹具"
        menuBar.addItem(rootItem)
        NSApp.mainMenu = menuBar

        library = CustomShapeDraftLibraryController(store: CustomShapeStore(root: storeRoot))
        library.onClosed = { recordEvent("library-closed") }
        library.show()
        recordEvent("started", ["bundle_id": Bundle.main.bundleIdentifier ?? "missing",
                                 "store_root": storeRoot.path,
                                 "sample_svg": sampleSVG.path,
                                 "real_controller": "CustomShapeDraftLibraryController"])

        Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { _ in
            if FileManager.default.fileExists(atPath: runDirectory.appendingPathComponent("stop").path) {
                recordEvent("stop-requested")
                NSApp.terminate(nil)
            }
        }
        Timer.scheduledTimer(withTimeInterval: 300, repeats: false) { _ in
            recordEvent("timeout", ["limit_seconds": 300])
            NSApp.terminate(nil)
        }
    }

    private func languageItem(_ title: String, _ action: Selector) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        return item
    }

    @objc private func setChinese() { setLanguage(.zh) }
    @objc private func setEnglish() { setLanguage(.en) }
    @objc private func setJapanese() { setLanguage(.ja) }
    @objc private func showLibrary() {
        library.show()
        recordEvent("library-raised")
    }

    private func setLanguage(_ language: AppLanguage) {
        Localization.current = language
        library.refreshLocalizedInterface()
        recordEvent("language-changed", ["language": language.rawValue])
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
    func applicationWillTerminate(_ notification: Notification) { recordEvent("application-will-terminate") }
}

let application = NSApplication.shared
let delegate = MainActor.assumeIsolated { FixtureDelegate() }
application.delegate = delegate
application.setActivationPolicy(.regular)
application.run()
