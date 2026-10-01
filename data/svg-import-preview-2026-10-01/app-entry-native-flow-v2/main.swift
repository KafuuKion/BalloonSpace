import AppKit
import Foundation
@testable import BalloonSpace

// This entry links the unchanged Release objects but never invokes production App startup.
private var fixtureDelegate: NativeFlowDelegate?

@MainActor
private final class NativeFlowDelegate: NSObject, NSApplicationDelegate {
    let output: URL
    private var production: AppDelegate?
    private var settings: SettingsWindowController?
    private var library: CustomShapeDraftLibraryController?
    private var failures = 0
    private var firstSettingsNumber: Int?
    private var firstLibraryNumber: Int?

    init(output: URL) { self.output = output }
    private func reflected<T>(_ name: String, as type: T.Type) -> T? {
        guard let production else { return nil }
        guard let value = Mirror(reflecting: production).children.first(where: { $0.label == name })?.value else { return nil }
        return value as? T ?? Mirror(reflecting: value).children.first?.value as? T
    }
    private func record(_ name: String, _ passed: Bool, _ detail: String = "") {
        if !passed { failures += 1 }
        let windows = NSApp.windows.filter(\.isVisible).map { ["number": $0.windowNumber, "level": $0.level.rawValue, "sheet": $0.attachedSheet != nil] as [String: Any] }
        let row: [String: Any] = ["check": name, "passed": passed, "detail": detail, "unix_time": Date().timeIntervalSince1970, "activation_policy": NSApp.activationPolicy().rawValue, "visible_windows": windows]
        let data = try! JSONSerialization.data(withJSONObject: row, options: [.sortedKeys]) + Data([10])
        let path = output.appendingPathComponent("checks.jsonl")
        if !FileManager.default.fileExists(atPath: path.path) { FileManager.default.createFile(atPath: path.path, contents: nil) }
        let handle = try! FileHandle(forWritingTo: path)
        try! handle.seekToEnd(); try! handle.write(contentsOf: data); try! handle.close()
    }
    private func later(_ body: @escaping @MainActor () -> Void) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.65) { body() }
    }
    func applicationDidFinishLaunching(_ notification: Notification) {
        production = AppDelegate()
        production?.openSettings()
        settings = reflected("settingsWindow", as: SettingsWindowController.self)
        record("actual-settings-controller", settings != nil && settings?.window?.isVisible == true)
        firstSettingsNumber = settings?.window?.windowNumber
        settings?.model.selectedTab = .balloons
        later { self.openLibrary() }
        DispatchQueue.main.asyncAfter(deadline: .now() + 20) { self.record("watchdog-timeout", false); NSApp.terminate(nil) }
    }
    private func openLibrary() {
        let pressed = settings?.window?.contentView.map { fixture_press_draft_button($0, L("自定义形状草稿") + "…") } ?? false
        record("settings-own-accessibility-button", pressed, "Only the fixture's own NSAccessibility tree; no AX permission or external UI control.")
        if !pressed {
            // Check callback wiring separately if SwiftUI does not expose the button in-process.
            settings?.model.openCustomShapeDrafts()
        }
        later {
            self.library = self.reflected("customShapeDraftsWindow", as: CustomShapeDraftLibraryController.self)
            self.firstLibraryNumber = self.library?.window?.windowNumber
            self.record("actual-draft-library-visible", self.library?.window?.isVisible == true && self.settings?.window?.isVisible == true)
            self.record("both-windows-regular", NSApp.activationPolicy() == .regular)
            self.settings?.window?.performClose(nil)
            self.later { self.settingsClosed() }
        }
    }
    private func settingsClosed() {
        record("settings-closed-library-still-visible", settings?.window?.isVisible == false && library?.window?.isVisible == true)
        record("library-keeps-regular-policy", NSApp.activationPolicy() == .regular)
        production?.openSettings()
        record("settings-reuses-controller-and-window", settings === reflected("settingsWindow", as: SettingsWindowController.self) && firstSettingsNumber == settings?.window?.windowNumber && settings?.window?.isVisible == true)
        settings?.model.openCustomShapeDrafts()
        later {
            self.record("library-reuses-controller-and-window", self.library === self.reflected("customShapeDraftsWindow", as: CustomShapeDraftLibraryController.self) && self.firstLibraryNumber == self.library?.window?.windowNumber)
            self.library?.window?.performClose(nil)
            self.later { self.libraryClosed() }
        }
    }
    private func libraryClosed() {
        record("library-closed-settings-still-visible", library?.window?.isVisible == false && settings?.window?.isVisible == true)
        record("settings-keeps-regular-policy", NSApp.activationPolicy() == .regular)
        settings?.window?.performClose(nil)
        later {
            self.record("both-ordinary-windows-closed", self.settings?.window?.isVisible == false && self.library?.hasVisibleWindows == false)
            let expected: NSApplication.ActivationPolicy = SettingsStore.shared.settings.showDockIcon ? .regular : .accessory
            self.record("last-window-restores-user-dock-preference", NSApp.activationPolicy() == expected)
            self.record("flow-complete", self.failures == 0)
            NSApp.terminate(nil)
        }
    }
}

@_cdecl("fixture_entry")
public func fixtureEntry(_ argc: Int32, _ argv: UnsafeMutablePointer<UnsafeMutablePointer<CChar>?>?) -> Int32 {
    guard argc == 2, let argument = argv?[1] else { return 2 }
    MainActor.assumeIsolated {
        let application = NSApplication.shared
        fixtureDelegate = NativeFlowDelegate(output: URL(fileURLWithPath: String(cString: argument), isDirectory: true))
        application.delegate = fixtureDelegate
        application.setActivationPolicy(.accessory)
        application.run()
    }
    return 0
}
