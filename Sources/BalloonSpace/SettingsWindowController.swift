import AppKit
import SwiftUI
import BalloonCore

/// 设置窗口（需求4.1.4）。应用是`.accessory`时窗口仍可获得焦点，因此打开时主动激活。
final class SettingsWindowController: NSWindowController {
    let model = SettingsModel()

    convenience init() {
        let hosting = NSHostingController(rootView: SettingsView(model: SettingsModel()))
        let window = NSWindow(contentViewController: hosting)
        window.title = L("BalloonSpace 设置")
        window.styleMask = [.titled, .closable, .miniaturizable]
        window.setContentSize(NSSize(width: 620, height: 560))
        self.init(window: window)
        // 用自己的model（上面为了构造窗口先建了一个临时的）
        hosting.rootView = SettingsView(model: model)
    }

    func show() {
        NSApp.activate(ignoringOtherApps: true)
        window?.center()
        showWindow(nil)
        window?.makeKeyAndOrderFront(nil)
    }
}
