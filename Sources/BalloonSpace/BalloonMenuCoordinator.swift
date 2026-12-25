import AppKit
import BalloonCore

/// Owns the application main menu, `NSStatusItem` status-bar menu, `ContextMenuController`,
/// `SettingsWindowController`, `CustomShapeDraftLibraryController`, and settings/menu mutations.
final class BalloonMenuCoordinator: NSObject, NSMenuDelegate, NSMenuItemValidation {
    struct Callbacks {
        var snapshot: () -> WorldSnapshot? = { nil }
        var windows: () -> [WindowObstacle] = { [] }
        var settings: () -> AppSettings = { AppSettings() }
        var balloonColors: () -> [BalloonColor] = { BalloonColor.presets }
        var registeredShapes: () -> [BalloonShape] = { [.round] }
        var availableShapes: () -> [BalloonShape] = { [.round] }
        var registeredCustomShapeNames: () -> [String: String] = { [:] }
        var meshAssetsByShape: () -> [String: BalloonMeshAsset] = { [:] }
        var onMenuVisibilityChanged: (Bool) -> Void = { _ in }
        var hotkeyTargets: (Bool) -> [BalloonID] = { _ in [] }
        var enqueue: ([WorldCommand]) -> Void = { _ in }
        var permitsCommand: (WorldCommand) -> Bool = { _ in true }
        var setPaused: (Bool) -> Void = { _ in }
        var togglePause: () -> Void = {}
        var mutateSettings: ((inout AppSettings) -> Void) -> Void = { _ in }
        var applyRenderingPreview: (AppSettings) -> Void = { _ in }
        var restartRendering: () -> Void = {}
        var releaseAllResources: () -> Void = {}
        var startRendering: () -> Void = {}
        var releaseEnergySource: () -> Void = {}
        var isWorldReleased: () -> Bool = { false }
        var isMenuBarIconVisible: () -> Bool = { true }
        var isDockIconEnabled: () -> Bool = { true }
        var usedDisplayScaleFallback: () -> Bool = { false }
        var setOnScaleSourceChanged: ((@escaping (Bool) -> Void) -> Void) = { _ in }
        var hotkeyConflicts: () -> Set<HotkeyAction> = { [] }
        var runHotkey: (HotkeyAction) -> Void = { _ in }
        var customGasSpecies: (String) -> GasSpecies? = { GasSpecies(rawValue: $0) }
        var customGasEntries: () -> [(species: GasSpecies, title: String)] = { [] }
        var pickCustomColor: (BalloonID) -> Void = { _ in }
        var resolveDecor: (BalloonShape) -> BalloonDecor = { _ in .none }
        var resolveDecorForSelection: (BalloonShape, OverlaySelection) -> BalloonDecor = { _, _ in .none }
        var randomBalloonCommand: () -> WorldCommand = { .addBalloon(shape: .round, color: .ice, decor: .none, count: 1) }
        var randomColorBalloonCommand: (BalloonShape) -> WorldCommand = { .addBalloon(shape: $0, color: .ice, decor: .none, count: 1) }
        var spawnCommand: (BalloonShape, BalloonColor) -> WorldCommand = { .addBalloon(shape: $0, color: $1, decor: .none, count: 1) }
        var customShapeStorageRoot: () -> URL = { NC7StableCheckpoint.rootURL.appendingPathComponent("custom-shapes", isDirectory: true) }
        var useCustomShapeCandidate: (CustomShapeCandidateStore.Snapshot) throws -> Void = { _ in }
        var onCustomShapeSaved: (CustomShapeRecord) -> Void = { _ in }
        var enqueueDocumentOpens: ([URL]) -> Void = { _ in }
        var saveWorldCopy: () -> Void = {}
        var openWorldFile: () -> Void = {}
        var requestAccessibility: () -> Void = {}
        var quit: () -> Void = {}
        var preparePressureCalibration: () -> Void = {}
        var checkForUpdates: () -> Void = {}
        var toWorldPoint: (NSPoint) -> Vector2 = { Vector2(x: Double($0.x), y: Double($0.y)) }
        var endpointToleranceMeters: () -> Double = { 0.01 }
        var effectiveTimeScale: () -> Double? = { 1.0 }
        var metricsSummaryText: () -> String = { "" }
    }

    var callbacks = Callbacks()

    private(set) var statusItem: NSStatusItem?
    private var statusMetricsItem: NSMenuItem?
    private var appMetricsItem: NSMenuItem?

    let contextMenu = ContextMenuController()
    private(set) var settingsWindow: SettingsWindowController?
    private(set) var customShapeDraftsWindow: CustomShapeDraftLibraryController?
    @MainActor let portableOpenSelection = CustomShapePortableOpenSelection()

    // MARK: - Wiring & Menus

    func configureContextMenu() {
        contextMenu.send = { [weak self] cmds in self?.callbacks.enqueue(cmds) }
        contextMenu.openSettings = { [weak self] in
            DispatchQueue.main.async { [weak self] in self?.openSettings() }
        }
        contextMenu.snapshot = { [weak self] in self?.callbacks.snapshot() }
        contextMenu.permitsCommand = { [weak self] cmd in self?.callbacks.permitsCommand(cmd) ?? true }
        contextMenu.pauseState = { [weak self] in self?.callbacks.snapshot()?.isPaused ?? false }
        contextMenu.setPaused = { [weak self] paused in self?.callbacks.setPaused(paused) }
        contextMenu.windows = { [weak self] in self?.callbacks.windows() ?? [] }
        contextMenu.shapes = { [weak self] in self?.callbacks.registeredShapes() ?? [] }
        contextMenu.shapeName = { [weak self] shape in self?.placementShapeName(shape) ?? shape.displayName }
        contextMenu.colors = { [weak self] in self?.callbacks.balloonColors() ?? BalloonColor.presets }
        contextMenu.gasEntries = { [weak self] nextContents in
            self?.gasMenuEntries(nextContents: nextContents) ?? MenuStructure.gasMenuEntries(nextContents: nextContents)
        }
        contextMenu.maxBalloonCount = { [weak self] in self?.callbacks.settings().maxBalloonCount ?? 20 }
        contextMenu.pickCustomColor = { [weak self] id in self?.callbacks.pickCustomColor(id) }
        contextMenu.resolveDecor = { [weak self] shape in self?.callbacks.resolveDecor(shape) ?? .none }
        contextMenu.overlayConfig = { [weak self] shape in self?.callbacks.settings().shapeOverlays[shape.rawValue] }
        contextMenu.resolveDecorForSelection = { [weak self] shape, selection in
            self?.callbacks.resolveDecorForSelection(shape, selection) ?? .none
        }
        contextMenu.connectionScope = { nil }
        contextMenu.connectionState = { [weak self] in
            ConnectionInteractionState(snapshot: self?.callbacks.snapshot(), scope: nil)
        }
        contextMenu.sendScopedConnectionCommand = { [weak self] command, _ in
            self?.callbacks.enqueue([command])
        }
        contextMenu.reconnectConnection = { [weak self] request in
            guard let self, let id = request.connection.id else { return }
            self.callbacks.enqueue([.reconnectConnectionToWindowEdge(connectionID: id,
                                                                      windowID: request.windowID,
                                                                      anchor: request.anchor)])
        }

        AddOneBalloonButton.send = { [weak self] cmds in self?.callbacks.enqueue(cmds) }
        AddOneBalloonButton.shapes = { [weak self] in self?.callbacks.registeredShapes() ?? [] }
        AddOneBalloonButton.resolveDecor = { [weak self] shape in self?.callbacks.resolveDecor(shape) ?? .none }
    }

    func configureApplicationMenus(headless: Bool) {
        configureMainMenu()
        if !headless {
            if statusItem == nil { configureStatusItem() }
            else {
                statusItem?.menu?.delegate = self
                rebuildStatusMenu()
            }
            statusItem?.isVisible = callbacks.isMenuBarIconVisible()
        }
        applyDockActivationPolicy(headless: headless)
    }

    func configureMainMenu() {
        let mainMenu = NSMenu()
        let appMenuItem = NSMenuItem(title: "BalloonSpace", action: nil, keyEquivalent: "")
        let appMenu = NSMenu()
        let metricsItem = NSMenuItem(title: L("正在读取性能数据…"), action: nil, keyEquivalent: "")
        metricsItem.isEnabled = false
        appMetricsItem = metricsItem
        appMenu.addItem(metricsItem)
        appMenu.addItem(.separator())
        appMenu.addItem(menuItem(L("新增气球"), #selector(addBalloon), "n"))
        appMenu.addItem(menuItem(L("全部充气一次"), #selector(inflateAll), "i"))
        appMenu.addItem(menuItem(L("全部换成氦气"), #selector(heliumAll), ""))
        appMenu.addItem(menuItem(L("重置气球"), #selector(resetBalloons), "r"))
        for item in worldFileMenuItems() { appMenu.addItem(item) }
        appMenu.addItem(menuItem(L("设置…"), #selector(openSettings), ","))
        appMenu.addItem(menuItem(L("立即检查更新…"), #selector(checkForUpdatesFromMenu), ""))
        appMenu.addItem(menuItem(L("请求辅助功能权限（事件模式追踪）"), #selector(requestAccessibility), ""))
        appMenu.addItem(.separator())
        let hideItem = NSMenuItem(title: L("隐藏 BalloonSpace"), action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        hideItem.target = NSApplication.shared
        appMenu.addItem(hideItem)
        appMenu.addItem(.separator())
        appMenu.addItem(menuItem(L("退出 BalloonSpace"), #selector(quit), "q"))
        appMenuItem.submenu = appMenu
        mainMenu.addItem(appMenuItem)

        let editTitle = L("编辑")
        let editMenu = NSMenu(title: editTitle)
        editMenu.addItem(withTitle: L("撤销"), action: Selector(("undo:")), keyEquivalent: "z")
        let redoItem = NSMenuItem(title: L("重做"), action: Selector(("redo:")), keyEquivalent: "z")
        redoItem.keyEquivalentModifierMask = [.command, .shift]
        editMenu.addItem(redoItem)
        editMenu.addItem(.separator())
        editMenu.addItem(withTitle: L("剪切"), action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: L("复制"), action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: L("粘贴"), action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(.separator())
        editMenu.addItem(withTitle: L("全选"), action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        let editMenuItem = NSMenuItem(title: editTitle, action: nil, keyEquivalent: "")
        editMenuItem.submenu = editMenu
        mainMenu.addItem(editMenuItem)

        NSApplication.shared.mainMenu = mainMenu
    }

    func configureStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.isVisible = true
        item.button?.image = Self.statusBarIcon()
        item.button?.imagePosition = .imageOnly
        item.button?.toolTip = "BalloonSpace"
        let menu = NSMenu()
        menu.autoenablesItems = false
        menu.delegate = self
        item.menu = menu
        statusItem = item
        rebuildStatusMenu()
    }

    static func statusBarIcon() -> NSImage? {
        if let image = NSImage(named: "MenuBarIcon") {
            image.isTemplate = true
            image.size = NSSize(width: 18, height: 18)
            return image
        }
        guard let symbol = NSImage(systemSymbolName: "balloon.fill", accessibilityDescription: "BalloonSpace") else {
            return nil
        }
        let configured = symbol.withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: 16, weight: .regular))
        let result = configured ?? symbol
        result.isTemplate = true
        return result
    }

    func menuWillOpen(_ menu: NSMenu) {
        callbacks.onMenuVisibilityChanged(true)
        if menu === statusItem?.menu {
            rebuildStatusMenu()
        }
    }

    func menuDidClose(_ menu: NSMenu) {
        callbacks.onMenuVisibilityChanged(false)
    }

    func rebuildStatusMenu() {
        guard let menu = statusItem?.menu else { return }
        menu.removeAllItems()
        let metrics = NSMenuItem(title: statusMetricsItem?.title ?? L("正在读取性能数据…"), action: nil, keyEquivalent: "")
        metrics.isEnabled = false
        statusMetricsItem = metrics
        menu.addItem(metrics)
        menu.addItem(.separator())

        for item in topLevelRuntimeItems() { menu.addItem(item) }
        menu.addItem(.separator())
        menu.addItem(submenu(L("气球操作"), items: balloonActionItems()))
        menu.addItem(submenu(L("系统操作"), items: systemActionItems()))
        menu.addItem(.separator())
        menu.addItem(menuItem(L("设置…"), #selector(openSettings), ""))
        menu.addItem(menuItem(L("退出 BalloonSpace"), #selector(quit), ""))
    }

    func updateMetricsTitle() {
        let text = callbacks.metricsSummaryText()
        guard !text.isEmpty else { return }
        statusMetricsItem?.title = text
        appMetricsItem?.title = text
    }

    func statusBarDiagnostics() -> [String: Any] {
        guard let item = statusItem, let button = item.button else {
            return ["present": false]
        }
        return [
            "present": true,
            "isVisible": item.isVisible,
            "thickness": NSStatusBar.system.thickness,
            "buttonWidth": Double(button.bounds.width),
            "buttonHeight": Double(button.bounds.height),
            "hasImage": button.image != nil,
            "menuItemCount": item.menu?.items.count ?? 0,
        ]
    }

    func showContextMenu(id: BalloonID?, selection: [BalloonID], at screenPoint: NSPoint, onClose: @escaping () -> Void) {
        contextMenu.show(for: id ?? selection.first, selection: selection, at: screenPoint,
                         clickWorldPoint: id == nil ? nil : callbacks.toWorldPoint(screenPoint), onClose: onClose)
    }

    func showConnectionMenu(_ connection: ConnectionSnapshot, scope: AnyObject?, at screenPoint: NSPoint, onClose: @escaping () -> Void) {
        contextMenu.showConnection(connection, scope: scope, at: screenPoint,
                                   worldPoint: callbacks.toWorldPoint(screenPoint),
                                   endpointTolerance: callbacks.endpointToleranceMeters(),
                                   onClose: onClose)
    }

    @objc func openSettings() {
        if settingsWindow == nil {
            let controller = SettingsWindowController()
            controller.model.usesDisplayScaleFallback = callbacks.usedDisplayScaleFallback()
            callbacks.setOnScaleSourceChanged { [weak model = controller.model] usesFallback in
                model?.usesDisplayScaleFallback = usesFallback
            }
            controller.model.send = { [weak self] cmds in self?.callbacks.enqueue(cmds) }
            controller.model.applyRenderingSliderPreview = { [weak self] s in self?.callbacks.applyRenderingPreview(s) }
            controller.model.tryTogglePause = { [weak self] in
                guard let self else { return false }
                if self.callbacks.isWorldReleased() { return true }
                self.callbacks.togglePause()
                return true
            }
            controller.model.resolveDecor = { [weak self] shape in self?.callbacks.resolveDecor(shape) ?? .none }
            controller.model.availableShapes = callbacks.registeredShapes()
            controller.model.customShapeNames = callbacks.registeredCustomShapeNames()
            controller.model.meshAssets = callbacks.meshAssetsByShape()
            controller.model.restartRendering = { [weak self] in self?.callbacks.restartRendering() }
            controller.model.requestQuit = { [weak self] in self?.callbacks.quit() }
            controller.model.removeAllBalloons = { [weak self] in self?.removeAllBalloons() }
            controller.model.isWorldReleased = callbacks.isWorldReleased()
            controller.model.handRotationControlsAvailable = true
            controller.model.grabSpinControlAvailable = true
            controller.model.openCustomShapeDrafts = { [weak self] in self?.openCustomShapeDrafts() }
            controller.model.openDroppedBalloonSpaceFiles = { [weak self] urls in self?.callbacks.enqueueDocumentOpens(urls) }
            controller.model.preparePressureCalibration = { [weak self] in self?.callbacks.preparePressureCalibration() }
            controller.model.checkForUpdates = { [weak self] in self?.callbacks.checkForUpdates() }
            controller.model.releaseApplicationEnergySource = { [weak self] in self?.callbacks.releaseEnergySource() }
            controller.model.gasSpeciesInUse = { [weak self] in
                Set((self?.callbacks.snapshot()?.gasSpeciesInUse ?? []).map(\.rawValue))
            }
            controller.restoreActivationPolicy = { [weak self] in
                self?.applyDockActivationPolicy(headless: LiquidReleaseBootstrap.isHeadless)
            }
            settingsWindow = controller
        }
        syncSettingsWindowState()
        settingsWindow?.show()
    }

    func syncSettingsWindowState() {
        guard let model = settingsWindow?.model else { return }
        let isPaused = callbacks.snapshot()?.isPaused ?? false
        if model.isPaused != isPaused { model.isPaused = isPaused }
        let released = callbacks.isWorldReleased()
        if model.isWorldReleased != released { model.isWorldReleased = released }
        let conflicts = callbacks.hotkeyConflicts()
        if model.conflicts != conflicts { model.conflicts = conflicts }
        let shapes = callbacks.registeredShapes()
        if model.availableShapes != shapes { model.availableShapes = shapes }
        let customNames = callbacks.registeredCustomShapeNames()
        if model.customShapeNames != customNames { model.customShapeNames = customNames }
        let assets = callbacks.meshAssetsByShape()
        if model.meshAssets.count != assets.count || Set(model.meshAssets.keys) != Set(assets.keys) {
            model.meshAssets = assets
        }
        let effScale = released ? nil : callbacks.effectiveTimeScale()
        if model.effectiveTimeScale != effScale { model.effectiveTimeScale = effScale }
    }

    func applyAppearanceSettings(_ settings: AppSettings, headless: Bool) {
        Localization.current = settings.language
        applyDockActivationPolicy(headless: headless)
        statusItem?.isVisible = !headless && settings.showMenuBarIcon
        settingsWindow?.refreshLocalizedInterface()
        if !headless { rebuildStatusMenu() }
    }

    func applyDockActivationPolicy(headless: Bool) {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            if headless {
                NSApp.setActivationPolicy(.prohibited)
                return
            }
            let settingsOpen = self.settingsWindow?.window?.isVisible ?? false
            let draftsOpen = self.customShapeDraftsWindow?.hasVisibleWindows ?? false
            NSApp.setActivationPolicy(self.callbacks.isDockIconEnabled() || settingsOpen || draftsOpen ? .regular : .accessory)
        }
    }

    @MainActor
    func openCustomShapeDrafts() {
        customShapeDraftLibrary().show()
    }

    @MainActor
    private func customShapeDraftLibrary() -> CustomShapeDraftLibraryController {
        if let existing = customShapeDraftsWindow { return existing }
        let store = CustomShapeStore(root: callbacks.customShapeStorageRoot())
        let controller = CustomShapeDraftLibraryController(store: store, portableOpenSelection: portableOpenSelection)
        controller.onUseCandidate = { [weak self] snapshot in
            guard let self else { throw CustomShapeError.unavailable([]) }
            try self.callbacks.useCustomShapeCandidate(snapshot)
        }
        controller.onSaved = { [weak self] record in
            self?.callbacks.onCustomShapeSaved(record)
        }
        controller.onClosed = { [weak self] in
            self?.applyDockActivationPolicy(headless: LiquidReleaseBootstrap.isHeadless)
        }
        customShapeDraftsWindow = controller
        return controller
    }

    // MARK: - NSMenuItemValidation & Builders

    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        guard callbacks.isWorldReleased() else { return true }
        let worldCommands: [Selector] = [#selector(addBalloon), #selector(inflateAll), #selector(heliumAll), #selector(resetBalloons)]
        return !worldCommands.contains { $0 == item.action }
    }

    private func menuItem(_ title: String, _ action: Selector, _ key: String) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.target = self
        return item
    }

    private func submenu(_ title: String, items: [NSMenuItem]) -> NSMenuItem {
        let parent = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        let sub = NSMenu(title: title)
        sub.autoenablesItems = false
        for item in items { sub.addItem(item) }
        parent.submenu = sub
        return parent
    }

    private func menu(of items: [NSMenuItem]) -> NSMenu {
        let m = NSMenu()
        m.autoenablesItems = false
        for item in items { m.addItem(item) }
        return m
    }

    private func hotkeyItem(_ title: String, _ action: HotkeyAction, enabled: Bool = true) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: #selector(runHotkeyFromMenu(_:)), keyEquivalent: "")
        item.target = self
        item.representedObject = action.rawValue
        item.isEnabled = enabled
        return item
    }

    private func checkItem(_ title: String, isOn: Bool, _ selector: Selector) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: selector, keyEquivalent: "")
        item.target = self
        item.state = isOn ? .on : .off
        return item
    }

    private func topLevelRuntimeItems() -> [NSMenuItem] {
        let paused = callbacks.snapshot()?.isPaused ?? false
        return MenuStructure.topLevelRuntimeItems(
            paused: paused,
            released: callbacks.isWorldReleased(),
            togglePause: { [weak self] in self?.callbacks.togglePause() },
            release: { [weak self] in self?.callbacks.releaseAllResources() },
            startRendering: { [weak self] in self?.callbacks.startRendering() }
        )
    }

    private func balloonActionItems() -> [NSMenuItem] {
        let s = callbacks.settings()
        let inflateOnce = menuItem(L("全部充气一次"), #selector(inflateAll), "")
        let inflateToMax = hotkeyItem(L("全部极限充气"), .inflateAllToMax, enabled: s.allowOverInflation)
        let autoInflateAll = hotkeyItem(L("全部启用自动充气"), .autoInflateAll)
        gateBulkItems([
            (inflateOnce, { .inflate(id: $0, mode: .once, cursor: nil) }, ContextMenuController.waterRefusedTip),
            (inflateToMax, { .inflate(id: $0, mode: .toMax, cursor: nil) }, ContextMenuController.toMaxRefusedTip),
            (autoInflateAll, { .autoInflate(id: $0, on: true) }, ContextMenuController.waterRefusedTip),
        ])
        var items: [NSMenuItem] = [
            inflateOnce,
            inflateToMax,
            menuItem(L("全部放气一次"), #selector(deflateAllOnce), ""),
            menuItem(L("全部完全放气"), #selector(deflateAllToEmpty), ""),
            hotkeyItem(L("解除全部连接"), .disconnectAll),
            hotkeyItem(L("全部解开气嘴"), .openAllNozzles),
            submenu(L("全部更换气体"), items: gasItems(#selector(setGasAll(_:)))),
            submenu(L("全部更换充气气体"), items: gasItems(#selector(setNextGasAll(_:)), nextContents: true)),
            autoInflateAll,
            menuItem(L("全部禁用自动充气"), #selector(disableAutoInflateAll), ""),
            MenuStructure.submenuParent(L("新增气球"), submenu: menu(of: addBalloonItems()), enabled: true),
            menuItem(L("移除全部气球"), #selector(removeAllBalloons), ""),
            menuItem(L("图案配置…"), #selector(openPatternSettings), ""),
            .separator(),
            layerMoveAllItem(.behind),
            layerMoveAllItem(.front),
            .separator(),
            checkItem(L("启用过充"), isOn: s.allowOverInflation, #selector(toggleOverInflation)),
            checkItem(L("启用过充恢复"), isOn: s.overInflationRecoveryEnabled, #selector(toggleOverInflationRecovery)),
        ]
        items.removeAll { $0.title.isEmpty && !$0.isSeparatorItem }
        return items
    }

    private func gateBulkItems(_ entries: [(item: NSMenuItem, command: (BalloonID) -> WorldCommand, refusedTip: String)]) {
        let ids = callbacks.hotkeyTargets(false)
        guard !ids.isEmpty else { return }
        for entry in entries {
            let permits = ids.map { callbacks.permitsCommand(entry.command($0)) }
            MenuStructure.gateBulk(entry.item, permits: permits, refusedTip: entry.refusedTip)
        }
    }

    private func layerMoveAllItem(_ layer: BalloonLayer) -> NSMenuItem {
        let balloons = callbacks.snapshot()?.balloons ?? []
        let windows = callbacks.windows()
        let hasBalloons = !balloons.isEmpty
        let allThere = hasBalloons && balloons.allSatisfy { $0.layer == layer && $0.layerIsExplicit }
        return MenuStructure.layerMoveItem(
            layer: layer, all: true, enabled: hasBalloons, isCurrentLayer: allThere,
            canMoveOnce: MenuStructure.canMoveOnce(balloons: balloons, windows: windows),
            once: { [weak self] in self?.moveAllBalloons(to: layer, sticky: false) },
            keep: { [weak self] target in self?.moveAllBalloons(to: target, sticky: true) })
    }

    private func moveAllBalloons(to layer: BalloonLayer, sticky: Bool) {
        let ids = allBalloonIDs()
        guard !ids.isEmpty else { return }
        callbacks.enqueue([.setLayer(ids: ids, layer: layer, sticky: sticky)])
    }

    private func systemActionItems() -> [NSMenuItem] {
        let s = callbacks.settings()
        var items = [
            checkItem(L("全局快捷键"), isOn: s.globalHotkeys, #selector(toggleGlobalHotkeys)),
            checkItem(MenuStructure.retreatDisabledTitle,
                      isOn: !s.retreatBehindEnabled && !s.retreatFrontEnabled, #selector(toggleRetreatDisabledAll)),
            checkItem(L("允许向窗口后方退避"), isOn: s.retreatBehindEnabled, #selector(toggleRetreatBehind)),
            checkItem(L("允许向窗口前方退避"), isOn: s.retreatFrontEnabled, #selector(toggleRetreatFront)),
            checkItem(L("节能模式"), isOn: s.energySavingModeManualEnabled, #selector(toggleEnergySavingManual)),
            checkItem(L("使用电池时启用节能模式"), isOn: s.energySavingModeOnBatteryEnabled, #selector(toggleEnergySavingOnBattery)),
            menuItem(L("重启渲染"), #selector(restartRenderingAction), ""),
        ]
        items += worldFileMenuItems()
        return items
    }

    private func worldFileMenuItems() -> [NSMenuItem] {
        [
            menuItem(L("另存世界副本…"), #selector(saveWorldCopyAction), ""),
            menuItem(L("打开世界存档…"), #selector(openWorldFileAction), ""),
        ]
    }

    private func gasMenuEntries(nextContents: Bool) -> [(species: GasSpecies, title: String)] {
        MenuStructure.gasMenuEntries(nextContents: nextContents) + callbacks.customGasEntries()
    }

    private func gasItems(_ selector: Selector, nextContents: Bool = false) -> [NSMenuItem] {
        gasMenuEntries(nextContents: nextContents).map { entry in
            let item = NSMenuItem(title: entry.title, action: selector, keyEquivalent: "")
            item.target = self
            item.representedObject = entry.species.rawValue
            return item
        }
    }

    private func placementShapeName(_ shape: BalloonShape) -> String {
        SettingsModel.configurableShapeName(shape, among: callbacks.registeredShapes(), names: callbacks.registeredCustomShapeNames())
    }

    private func addBalloonItems() -> [NSMenuItem] {
        let colors = callbacks.balloonColors()
        var items: [NSMenuItem] = [
            MenuStructure.actionItem(L("随机气球"), enabled: true) { [weak self] in
                guard let self else { return }
                self.callbacks.enqueue([self.callbacks.randomBalloonCommand()])
            }
        ]
        items.append(contentsOf: callbacks.registeredShapes().map { shape in
            var colorItems: [NSMenuItem] = [
                MenuStructure.actionItem(L("随机颜色"), enabled: true) { [weak self] in
                    guard let self else { return }
                    self.callbacks.enqueue([self.callbacks.randomColorBalloonCommand(shape)])
                }
            ]
            colorItems.append(contentsOf: colors.map { color -> NSMenuItem in
                let item = NSMenuItem(title: color.key, action: nil, keyEquivalent: "")
                var patternItems: [NSMenuItem] = []
                let asConfigured = NSMenuItem(title: L("按颜色配置"), action: #selector(addBalloonFromMenu(_:)), keyEquivalent: "")
                asConfigured.target = self
                asConfigured.representedObject = [shape.rawValue, color.key, ""]
                patternItems.append(asConfigured)
                patternItems.append(.separator())
                for (key, name) in ContextMenuController.patternChoices {
                    let pi = NSMenuItem(title: name, action: #selector(addBalloonFromMenu(_:)), keyEquivalent: "")
                    pi.target = self
                    pi.representedObject = [shape.rawValue, color.key, key]
                    patternItems.append(pi)
                }
                item.submenu = NSMenu()
                for p in patternItems { item.submenu?.addItem(p) }
                item.submenu?.autoenablesItems = false
                return item
            })
            return MenuStructure.submenuParent(placementShapeName(shape), submenu: menu(of: colorItems), enabled: true)
        })
        return items
    }

    private func allBalloonIDs() -> [BalloonID] {
        callbacks.snapshot()?.balloons.map(\.id) ?? []
    }

    // MARK: - @objc Actions

    @objc private func checkForUpdatesFromMenu() {
        callbacks.checkForUpdates()
    }

    @objc private func runHotkeyFromMenu(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let action = HotkeyAction(rawValue: raw) else { return }
        callbacks.runHotkey(action)
    }

    @objc private func addBalloon() {
        callbacks.enqueue([callbacks.randomBalloonCommand()])
    }

    @objc private func addBalloonFromMenu(_ sender: NSMenuItem) {
        guard let parts = sender.representedObject as? [String], parts.count >= 2,
              let shape = BalloonShape(rawValue: parts[0]) else { return }
        var color = callbacks.balloonColors().first(where: { $0.key == parts[1] }) ?? .ice
        if parts.count >= 3, !parts[2].isEmpty { color.pattern = parts[2] }
        callbacks.enqueue([callbacks.spawnCommand(shape, color)])
    }

    @objc private func inflateAll() {
        callbacks.enqueue(callbacks.hotkeyTargets(false).map { .inflate(id: $0, mode: .once, cursor: nil) })
    }

    @objc private func heliumAll() {
        callbacks.enqueue(allBalloonIDs().map { .setGas(id: $0, species: .helium) })
    }

    @objc private func deflateAllOnce() {
        callbacks.enqueue(allBalloonIDs().map { .inflate(id: $0, mode: .deflateOnce, cursor: nil) })
    }

    @objc private func deflateAllToEmpty() {
        callbacks.enqueue(allBalloonIDs().map { .inflate(id: $0, mode: .toEmpty, cursor: nil) })
    }

    @objc private func disableAutoInflateAll() {
        callbacks.enqueue(allBalloonIDs().map { .autoInflate(id: $0, on: false) })
    }

    @objc private func removeAllBalloons() {
        callbacks.enqueue(allBalloonIDs().map { .removeBalloon(id: $0) })
    }

    @objc private func resetBalloons() {
        let ids = allBalloonIDs()
        let shape = callbacks.registeredShapes().first ?? .round
        let decor = callbacks.resolveDecor(shape)
        var cmds: [WorldCommand] = ids.map { .removeBalloon(id: $0) }
        cmds.append(.addBalloon(shape: shape, color: .ice, decor: decor, count: 1))
        callbacks.enqueue(cmds)
    }

    @objc private func setGasAll(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let species = callbacks.customGasSpecies(raw) else { return }
        callbacks.enqueue(allBalloonIDs().map { .setGas(id: $0, species: species) })
    }

    @objc private func setNextGasAll(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let species = callbacks.customGasSpecies(raw) else { return }
        callbacks.enqueue([.setNextGas(species: species)])
    }

    @objc private func openPatternSettings() {
        openSettings()
        settingsWindow?.model.selectedTab = .patterns
    }

    @objc private func togglePause() { callbacks.togglePause() }
    @objc private func toggleOverInflation() { callbacks.mutateSettings { $0.allowOverInflation.toggle() } }
    @objc private func toggleOverInflationRecovery() { callbacks.mutateSettings { $0.overInflationRecoveryEnabled.toggle() } }
    @objc private func toggleGlobalHotkeys() { callbacks.mutateSettings { $0.globalHotkeys.toggle() } }
    @objc private func toggleRetreatDisabledAll() {
        callbacks.mutateSettings {
            let disable = $0.retreatBehindEnabled || $0.retreatFrontEnabled
            $0.retreatBehindEnabled = !disable
            $0.retreatFrontEnabled = !disable
        }
    }
    @objc private func toggleRetreatBehind() { callbacks.mutateSettings { $0.retreatBehindEnabled.toggle() } }
    @objc private func toggleRetreatFront() { callbacks.mutateSettings { $0.retreatFrontEnabled.toggle() } }
    @objc private func toggleEnergySavingManual() { callbacks.mutateSettings { $0.energySavingModeManualEnabled.toggle() } }
    @objc private func toggleEnergySavingOnBattery() { callbacks.mutateSettings { $0.energySavingModeOnBatteryEnabled.toggle() } }
    @objc private func restartRenderingAction() { callbacks.restartRendering() }
    @objc private func saveWorldCopyAction() { callbacks.saveWorldCopy() }
    @objc private func openWorldFileAction() { callbacks.openWorldFile() }
    @objc private func requestAccessibility() { callbacks.requestAccessibility() }
    @objc private func quit() { callbacks.quit() }
}
