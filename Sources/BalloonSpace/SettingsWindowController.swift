import AppKit
import SwiftUI
import BalloonCore

/// The field editor precedes the window in AppKit's responder chain, so text
/// editing keeps its own undo. The window handles library actions only while
/// the library list is visible.
final class SettingsWindow: NSWindow {
    weak var settingsModel: SettingsModel?

    override func responds(to selector: Selector!) -> Bool {
        if selector == #selector(SettingsWindow.undo(_:)) || selector == #selector(SettingsWindow.redo(_:)) {
            return settingsModel?.materialCurveLibrarySession.ownsLibraryUndo == true
        }
        return super.responds(to: selector)
    }

    @objc func undo(_ sender: Any?) { settingsModel?.materialCurveLibrarySession.undoChange() }
    @objc func redo(_ sender: Any?) { settingsModel?.materialCurveLibrarySession.redoChange() }

    override func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        if menuItem.action == #selector(SettingsWindow.undo(_:)) {
            return settingsModel?.materialCurveLibrarySession.canUndoChange == true
        }
        if menuItem.action == #selector(SettingsWindow.redo(_:)) {
            return settingsModel?.materialCurveLibrarySession.canRedoChange == true
        }
        return super.validateMenuItem(menuItem)
    }
}

/// 设置窗口（macOS 26/27 原生 Liquid Glass 侧栏布局）。
/// 需求4.1.2要求「应用设置窗口层级与普通窗口相同，在Dock中正常显示」：应用平时是`.accessory`（不占Dock），
/// 因此设置窗口打开期间临时切到`.regular`，关闭时按「显示Dock栏图标」设置切回去。
final class SettingsWindowController: NSWindowController, NSWindowDelegate {
    private static let defaultWindowSize = NSSize(width: 840, height: 640)

    let model = SettingsModel()

    convenience init() {
        let initialSize = Self.defaultWindowSize
        let window = SettingsWindow(
            contentRect: NSRect(origin: .zero, size: initialSize),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        let toolbar = NSToolbar(identifier: "BalloonSpaceSettingsToolbar")
        window.toolbar = toolbar
        window.toolbarStyle = .unifiedCompact
        window.titleVisibility = .visible
        window.titlebarSeparatorStyle = .none
        window.isMovableByWindowBackground = false
        window.title = L("BalloonSpace 设置")
        window.level = .normal
        // 设置窗口跟着当前Space走，不要把用户拽回去：
        // 气球覆盖层是`.canJoinAllSpaces`，在任何Space点到气球都会激活本应用；
        // `.moveToActiveSpace`让设置窗口移动到当前Space，不切走桌面。
        window.collectionBehavior.insert(.moveToActiveSpace)
        window.isReleasedWhenClosed = false
        window.minSize = NSSize(width: SettingsView.minimumWindowWidth, height: SettingsView.minimumWindowHeight)
        window.setFrameAutosaveName("BalloonSpaceSettingsV2")
        self.init(window: window)
        window.settingsModel = model
        window.delegate = self
        let hosting = NSHostingController(rootView: SettingsView(model: model))
        hosting.sizingOptions = []
        window.contentViewController = hosting
        window.setContentSize(initialSize)
    }

    /// 关闭后要不要回到`.accessory`（由App按「显示Dock栏图标」设置注入）。
    var restoreActivationPolicy: () -> Void = {}

    func refreshLocalizedInterface() {
        window?.title = L("BalloonSpace 设置")
        MainActor.assumeIsolated { model.pressureCalibrationController?.refreshLocalizedInterface() }
        model.objectWillChange.send()
    }

    func show() {
        if NSApp.activationPolicy() != .regular { NSApp.setActivationPolicy(.regular) }
        NSApp.activate(ignoringOtherApps: true)
        if window?.isVisible != true { window?.center() }
        showWindow(nil)
        window?.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) {
        model.cancelRenderingSlider()
        restoreActivationPolicy()
    }
}
