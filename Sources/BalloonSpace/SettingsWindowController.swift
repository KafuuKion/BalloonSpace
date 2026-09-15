import AppKit
import SwiftUI
import BalloonCore

/// 设置窗口（需求4.1.4）。
/// 需求4.1.2要求「应用设置窗口层级与普通窗口相同，在Dock中正常显示」：应用平时是`.accessory`（不占Dock），
/// 因此设置窗口打开期间临时切到`.regular`，关闭时按「显示Dock栏图标」设置切回去。
final class SettingsWindowController: NSWindowController, NSWindowDelegate {
    let model = SettingsModel()

    convenience init() {
        let hosting = NSHostingController(rootView: SettingsView(model: SettingsModel()))
        let window = NSWindow(contentViewController: hosting)
        window.title = L("BalloonSpace 设置")
        window.styleMask = [.titled, .closable, .miniaturizable]
        window.setContentSize(NSSize(width: 620, height: 560))
        window.level = .normal
        window.isReleasedWhenClosed = false
        self.init(window: window)
        window.delegate = self
        // 用自己的model（上面为了构造窗口先建了一个临时的）
        hosting.rootView = SettingsView(model: model)
    }

    /// 关闭后要不要回到`.accessory`（由App按「显示Dock栏图标」设置注入）。
    var restoreActivationPolicy: () -> Void = {}

    func show() {
        if NSApp.activationPolicy() != .regular { NSApp.setActivationPolicy(.regular) }
        NSApp.activate(ignoringOtherApps: true)
        if window?.isVisible != true { window?.center() }
        showWindow(nil)
        window?.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) {
        restoreActivationPolicy()
    }
}
