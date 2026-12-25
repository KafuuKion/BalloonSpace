import AppKit
import BalloonCore

/// Owns pointer input routing (`InputRouter`), global/local `NSEvent` monitors,
/// `HotkeyManager`, `NSColorPanel` live color picking, and click-through synchronization.
final class BalloonInteractionCoordinator: NSObject {
    let router = InputRouter()
    let hotkeys = HotkeyManager()

    private var mouseMonitor: Any?
    private var backgroundClickMonitor: Any?
    private var flagsMonitor: Any?
    private var localFlagsMonitor: Any?
    private var colorTargetID: BalloonID?

    var lastSelectedID: BalloonID?

    var onWake: (() -> Void)?
    var readSnapshot: (() -> WorldSnapshot?)?
    var readObstacles: (() -> ObstacleSnapshot)?
    var enqueueCommands: (([WorldCommand]) -> Void)?
    var onOpenContextMenu: ((BalloonID?, [BalloonID], NSPoint, (() -> Void)?) -> Void)?
    var onOpenConnectionMenu: ((ConnectionSnapshot, AnyObject?, NSPoint, (() -> Void)?) -> Void)?
    var onHotkey: ((HotkeyAction) -> Void)?
    var colorLookup: ((BalloonID) -> BalloonColor?)?

    override init() {
        super.init()
        hotkeys.perform = { [weak self] action in
            self?.onHotkey?(action)
        }
    }

    deinit {
        removeMonitors()
    }

    func configure(layers: LayerManager, displays: DisplayManager, settings: AppSettings,
                   isPresented: @escaping () -> Bool,
                   worldGeneration: @escaping () -> UUID,
                   allowsNewHold: @escaping () -> Bool,
                   interceptClick: @escaping (NSPoint) -> Bool = { _ in false }) {
        layers.router = router
        router.bindings = settings.interactionBindings
        router.send = { [weak self] commands in
            guard let self else { return }
            for command in commands {
                switch command {
                case let .grabBegin(id, _):
                    self.lastSelectedID = id
                case let .selectionChanged(ids):
                    if let last = ids.last { self.lastSelectedID = last }
                default:
                    break
                }
            }
            self.enqueueCommands?(commands)
        }
        router.snapshot = { [weak self] in
            self?.readSnapshot?()
        }
        router.toWorld = { [displays] point in
            displays.toWorld(point)
        }
        syncDisplayScale(displays: displays)
        router.onMarquee = { [weak layers, displays] rect in
            DispatchQueue.main.async {
                layers?.showMarquee(rect, displays: displays)
            }
        }
        router.openContextMenu = { [weak self] id, selection, point, done in
            guard let self, let open = self.onOpenContextMenu else { done(); return }
            open(id, selection, point, done)
        }
        router.openConnectionMenu = { [weak self] connection, scope, point, done in
            guard let self, let open = self.onOpenConnectionMenu else { done(); return }
            open(connection, scope, point, done)
        }
        router.connectionState = { [weak self] in
            ConnectionInteractionState(snapshot: self?.readSnapshot?(), scope: self)
        }
        router.connectionScope = { [weak self] in self }
        router.beginConnectionDrag = { [weak self] request in
            guard let self, let connID = request.connection.id else { return false }
            self.enqueueCommands?([.connectionDragBegin(connectionID: connID,
                                                        materialS: request.materialPosition,
                                                        worldPoint: request.worldPoint)])
            return true
        }
        router.moveConnectionDrag = { [weak self] worldPoint, _ in
            self?.enqueueCommands?([.connectionDragMove(worldPoint: worldPoint)])
        }
        router.endConnectionDrag = { [weak self] _, _ in
            self?.enqueueCommands?([.connectionDragEnd])
        }
        router.isCurrentWorldPresented = isPresented
        router.presentedWorldGeneration = worldGeneration
        router.allowsNewPointerHold = allowsNewHold
        router.interceptClick = interceptClick
        router.onBackgroundClick = { [weak self] in
            self?.onWake?()
        }
    }

    func syncDisplayScale(displays: DisplayManager) {
        router.pointsToMeters = AppDelegate.routerPointsToMeters(pointsPerMeter: displays.pointsPerMeter)
    }

    func applySettings(_ settings: AppSettings, headless: Bool) {
        router.bindings = settings.interactionBindings
        if !headless {
            hotkeys.apply(settings: settings)
        }
    }

    func installMonitors(layers: LayerManager) {
        removeMonitors()
        mouseMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged, .rightMouseDragged]) { [weak self, weak layers] _ in
            guard let self, !self.router.capturesRegardlessOfHit else { return }
            layers?.updateClickThrough(at: NSEvent.mouseLocation)
        }
        backgroundClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown]) { [weak self] event in
            self?.router.backgroundClick(for: event)
        }
        flagsMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.flagsChanged]) { [weak self, weak layers] event in
            let delivery = MainActor.assumeIsolated { layers?.futurePressureHost?.captureAuxiliary(event) }
            self?.router.flagsChanged(event.modifierFlags, timestamp: event.timestamp)
            MainActor.assumeIsolated { delivery?() }
        }
        localFlagsMonitor = NSEvent.addLocalMonitorForEvents(matching: [.flagsChanged]) { [weak self, weak layers] event in
            let delivery = MainActor.assumeIsolated { layers?.futurePressureHost?.captureAuxiliary(event) }
            self?.router.flagsChanged(event.modifierFlags, timestamp: event.timestamp)
            MainActor.assumeIsolated { delivery?() }
            return event
        }
    }

    func removeMonitors() {
        if let mouseMonitor { NSEvent.removeMonitor(mouseMonitor); self.mouseMonitor = nil }
        if let backgroundClickMonitor { NSEvent.removeMonitor(backgroundClickMonitor); self.backgroundClickMonitor = nil }
        if let flagsMonitor { NSEvent.removeMonitor(flagsMonitor); self.flagsMonitor = nil }
        if let localFlagsMonitor { NSEvent.removeMonitor(localFlagsMonitor); self.localFlagsMonitor = nil }
    }

    func stop() {
        hotkeys.stop()
        removeMonitors()
    }

    func updateClickThrough(layers: LayerManager) {
        layers.updateClickThrough(at: NSEvent.mouseLocation)
    }

    func cancelCurrentInteraction(layers: LayerManager) {
        layers.invalidateFuturePressure()
        router.cancelCurrentInteraction()
    }

    func hotkeyTargets(selectedOnly: Bool) -> [BalloonID] {
        guard let snap = readSnapshot?() else { return [] }
        if !selectedOnly { return snap.balloons.map(\.id) }
        let selected = snap.balloons.filter(\.isSelected).map(\.id)
        if !selected.isEmpty { return selected }
        if let last = lastSelectedID, snap.balloons.contains(where: { $0.id == last }) {
            return [last]
        }
        return []
    }

    func pickColor(for id: BalloonID) {
        guard let current = colorLookup?(id) else { return }
        let panel = NSColorPanel.shared
        panel.showsAlpha = true
        panel.setTarget(nil)
        panel.setAction(nil)
        panel.color = NSColor(srgbRed: current.red, green: current.green, blue: current.blue, alpha: current.alpha)
        panel.setTarget(self)
        panel.setAction(#selector(colorPanelChanged(_:)))
        colorTargetID = id
        panel.makeKeyAndOrderFront(nil)
    }

    @objc private func colorPanelChanged(_ sender: NSColorPanel) {
        guard let id = colorTargetID,
              let rgb = sender.color.usingColorSpace(.sRGB),
              var color = colorLookup?(id) else { return }
        color.key = "custom"
        color.red = Double(rgb.redComponent)
        color.green = Double(rgb.greenComponent)
        color.blue = Double(rgb.blueComponent)
        color.alpha = Double(rgb.alphaComponent)
        enqueueCommands?([.setColor(id: id, color: color)])
    }
}
