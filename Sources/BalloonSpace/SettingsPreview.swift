import AppKit
import SwiftUI
import BalloonCore

/// 设置界面的离屏预览（验收用，需求方要求优先离屏验证）：把每个页签渲染成PNG，不需要点亮屏幕。
/// 用`NSHostingView`离屏布局后走`bitmapImageRepForCachingDisplay`取位图。
enum SettingsPreview {
    /// 按形状建的新版 v2 资产索引（`Resources/meshes-v2/*.balloonmesh2`），与运行期 `AppDelegate.meshAssetsByShape` 同源。
    private static func loadMeshAssets() -> [String: BalloonMeshAsset] {
        let fm = FileManager.default
        let v2Dir = URL(fileURLWithPath: fm.currentDirectoryPath).appendingPathComponent("Resources/meshes-v2")
        let decoder = JSONDecoder()
        var out: [String: BalloonMeshAsset] = [:]
        if let names = try? fm.contentsOfDirectory(atPath: v2Dir.path) {
            for name in names where name.hasSuffix(".balloonmesh2") {
                guard let data = try? Data(contentsOf: v2Dir.appendingPathComponent(name)),
                      let assetV2 = try? decoder.decode(BalloonMeshAssetV2.self, from: data) else { continue }
                out[assetV2.shape] = assetV2.toLegacyAsset()
            }
        }
        return out
    }

    static func run(outputDirectory: String) {
        let fm = FileManager.default
        try? fm.createDirectory(atPath: outputDirectory, withIntermediateDirectories: true)
        let model = SettingsModel()
        model.meshAssets = loadMeshAssets()
        let size = NSSize(width: 660, height: 680)
        let tabs: [(String, AnyView)] = [
            ("general", AnyView(GeneralSettingsTab(model: model))),
            ("colors", AnyView(ColorSettingsTab(model: model))),
            ("patterns", AnyView(PatternSettingsTab(model: model))),
            ("balloons", AnyView(BalloonSettingsTab(model: model))),
            ("physics", AnyView(PhysicsSettingsTab(model: model))),
            ("power", AnyView(PowerSettingsTab(model: model))),
            ("hotkeys", AnyView(HotkeySettingsTab(model: model)))
        ]
        render(tabs: tabs, size: size, outputDirectory: outputDirectory)

        // 逐个在完整 NavigationSplitView 侧栏窗口（macOS 26/27 默认尺寸 840×640）中验收全部 7 个分类，
        // 特别验证切换至「图案」及切回其他分类时侧边栏、标题栏安全区与两栏内容均无错乱！
        let fullWindowSize = NSSize(width: 840, height: 640)
        var fullWindowTabs: [(String, AnyView)] = []
        for tab in SettingsTabID.allCases {
            let tabModel = SettingsModel()
            tabModel.meshAssets = model.meshAssets
            tabModel.selectedTab = tab
            fullWindowTabs.append(("all-\(tab.rawValue)", AnyView(SettingsView(model: tabModel))))
        }
        render(tabs: fullWindowTabs, size: fullWindowSize, outputDirectory: outputDirectory)

        // 「图案配置」页签按详情栏最小尺寸（620×520）单独验收。
        render(tabs: [("patterns-min", AnyView(PatternSettingsTab(model: model)))],
              size: NSSize(width: 620, height: SettingsView.minimumWindowHeight),
              outputDirectory: outputDirectory)
        print("写入 \(outputDirectory)")
    }

    private static func render(tabs: [(String, AnyView)], size: NSSize, outputDirectory: String) {
        for (name, view) in tabs {
            let host = NSHostingView(rootView: view.frame(width: size.width, height: size.height))
            host.frame = NSRect(origin: .zero, size: size)
            // 必须挂在一个真正的窗口上：List在macOS由NSTableView支撑，没有窗口时完全不绘制（本机实测整张空白）。
            // 窗口放到屏幕外，既不打扰用户也能正常布局与绘制。
            let isFullWindow = name == "all" || name.hasPrefix("all-")
            let mask: NSWindow.StyleMask = isFullWindow ? [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView] : [.titled]
            let window = NSWindow(contentRect: NSRect(origin: NSPoint(x: -20000, y: -20000), size: size),
                                  styleMask: mask, backing: .buffered, defer: false)
            if isFullWindow {
                let toolbar = NSToolbar(identifier: "BalloonSpaceSettingsPreviewToolbar")
                window.toolbar = toolbar
                window.toolbarStyle = .unifiedCompact
                window.titleVisibility = .visible
                window.titlebarSeparatorStyle = .none
            }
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
            // 「图案配置」页签第一次为某个形状出真管线预览要先物理静置一次（`PatternRenderPreview`
            // 按形状缓存，只有第一次贵；debug构建没有优化，实测能到5秒量级），多等一段时间，
            // 不然离屏截图会截在「还没渲染完、仍是线稿」的那一帧。
            let extra = name.contains("pattern") ? 8.0 : 0.6
            RunLoop.current.run(until: Date().addingTimeInterval(extra))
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

            // 第16条第1项的直接验证：把左栏（第一个找到的`NSScrollView`）滚到底，
            // 再截一张——真的能滚到底部内容，才证明「整栏可滚」不是嘴上说说。
            if name.contains("pattern"), let scrollView = firstScrollView(in: host) {
                scrollView.documentView?.scroll(NSPoint(x: 0, y: scrollView.documentView?.bounds.maxY ?? 0))
                window.orderFront(nil)
                host.layoutSubtreeIfNeeded()
                RunLoop.current.run(until: Date().addingTimeInterval(0.3))
                if let rep2 = host.bitmapImageRepForCachingDisplay(in: host.bounds) {
                    host.cacheDisplay(in: host.bounds, to: rep2)
                    if let png2 = rep2.representation(using: .png, properties: [:]) {
                        let url2 = URL(fileURLWithPath: "\(outputDirectory)/settings-\(name)-scrolled.png")
                        try? png2.write(to: url2)
                        print("\(name)-scrolled：滚到底部后再截一张 → \(url2.lastPathComponent)")
                    }
                }
                window.orderOut(nil)
            }
        }
    }

    /// 深度优先找第一个`NSScrollView`（「图案配置」页签左栏最外层就是它）。
    private static func firstScrollView(in view: NSView) -> NSScrollView? {
        if let sv = view as? NSScrollView { return sv }
        for sub in view.subviews {
            if let found = firstScrollView(in: sub) { return found }
        }
        return nil
    }
}
