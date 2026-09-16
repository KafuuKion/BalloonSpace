import AppKit
import SwiftUI
import BalloonCore

/// 设置窗口（需求4.1.4）。
/// 需求4.1.2要求「应用设置窗口层级与普通窗口相同，在Dock中正常显示」：应用平时是`.accessory`（不占Dock），
/// 因此设置窗口打开期间临时切到`.regular`，关闭时按「显示Dock栏图标」设置切回去。
final class SettingsWindowController: NSWindowController, NSWindowDelegate {
    let model = SettingsModel()

    convenience init() {
        // 先用最终的style mask建窗口，再挂内容视图：先`NSWindow(contentViewController:)`再改`styleMask`时，
        // 内容视图的frame不会跟着重算，页签栏会错位、上方露出一条窗口底色的条带（需求方2026-09-16截图）。
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 660, height: 620),
                              styleMask: [.titled, .closable, .miniaturizable, .resizable],
                              backing: .buffered, defer: false)
        window.title = L("BalloonSpace 设置")
        window.level = .normal
        window.isReleasedWhenClosed = false
        window.setFrameAutosaveName("BalloonSpaceSettings")
        self.init(window: window)
        window.delegate = self
        window.contentViewController = NSHostingController(rootView: SettingsView(model: model))
        window.setContentSize(NSSize(width: 660, height: 620))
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
