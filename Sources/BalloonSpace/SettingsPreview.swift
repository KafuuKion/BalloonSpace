import AppKit
import SwiftUI

/// 设置界面的离屏预览（验收用，需求方要求优先离屏验证）：把每个页签渲染成PNG，不需要点亮屏幕。
/// 用`NSHostingView`离屏布局后走`bitmapImageRepForCachingDisplay`取位图。
enum SettingsPreview {
    static func run(outputDirectory: String) {
        let fm = FileManager.default
        try? fm.createDirectory(atPath: outputDirectory, withIntermediateDirectories: true)
        let model = SettingsModel()
        let size = NSSize(width: 640, height: 720)
        let tabs: [(String, AnyView)] = [
            ("general", AnyView(GeneralSettingsTab(model: model))),
            ("colors", AnyView(ColorSettingsTab(model: model))),
            ("balloons", AnyView(BalloonSettingsTab(model: model))),
            ("physics", AnyView(PhysicsSettingsTab(model: model))),
            ("hotkeys", AnyView(HotkeySettingsTab(model: model))),
            ("all", AnyView(SettingsView(model: model)))
        ]
        for (name, view) in tabs {
            let host = NSHostingView(rootView: view.frame(width: size.width, height: size.height))
            host.frame = NSRect(origin: .zero, size: size)
            // 必须挂在一个真正的窗口上：List在macOS由NSTableView支撑，没有窗口时完全不绘制（本机实测整张空白）。
            // 窗口放到屏幕外，既不打扰用户也能正常布局与绘制。
            let window = NSWindow(contentRect: NSRect(origin: NSPoint(x: -20000, y: -20000), size: size),
                                  styleMask: [.titled], backing: .buffered, defer: false)
            // 标题栏会占去高度：先定内容尺寸，再让宿主视图铺满内容区，否则顶部内容被裁掉
            window.setContentSize(size)
            // 宿主视图本身透明：不铺底色时截图背景是白的，浅色文字与控件看不见（本机实测）
            window.backgroundColor = .windowBackgroundColor
            host.wantsLayer = true
            host.layer?.backgroundColor = NSColor.windowBackgroundColor.cgColor
            window.contentView = host
            host.frame = window.contentView?.bounds ?? NSRect(origin: .zero, size: size)
            window.orderFront(nil)
            host.layoutSubtreeIfNeeded()
            RunLoop.current.run(until: Date().addingTimeInterval(0.6))
            host.layoutSubtreeIfNeeded()
            RunLoop.current.run(until: Date().addingTimeInterval(0.2))
            guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else {
                print("\(name)：无法建位图")
                window.orderOut(nil)
                continue
            }
            host.cacheDisplay(in: host.bounds, to: rep)
            window.orderOut(nil)
            guard let png = rep.representation(using: .png, properties: [:]) else { continue }
            let url = URL(fileURLWithPath: "\(outputDirectory)/settings-\(name).png")
            try? png.write(to: url)
            print("\(name)：\(Int(size.width))×\(Int(size.height)) → \(url.lastPathComponent)")
        }
        print("写入 \(outputDirectory)")
    }
}
