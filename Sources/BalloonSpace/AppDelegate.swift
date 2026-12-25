import AppKit
import BalloonCore
import BalloonMeshKit
import BalloonSolverV3
import IOKit.ps
import QuartzCore
import UniformTypeIdentifiers

/// Pure predicate deciding whether `BalloonRenderer` must rebuild pattern image slices or prepared overlays.
enum OverlaySettingsSync {
    struct Decision: Equatable {
        var rebuildTextures: Bool
        var rebuildPrepared: Bool
    }

    private static func sameRenderInputs(_ a: [PatternImage], _ b: [PatternImage]) -> Bool {
        a.count == b.count && zip(a, b).allSatisfy { old, new in
            old.id == new.id && old.sha256 == new.sha256 &&
            old.pixelWidth == new.pixelWidth && old.pixelHeight == new.pixelHeight &&
            old.isMonochrome == new.isMonochrome && old.hasAlpha == new.hasAlpha
        }
    }

    static func decide(previous: AppSettings?, current: AppSettings) -> Decision {
        let imagesChanged = previous.map {
            !sameRenderInputs($0.patternImages, current.patternImages)
        } ?? true
        let preparedChanged = imagesChanged
            || previous?.shapeOverlays != current.shapeOverlays
            || previous?.colors != current.colors
        return Decision(rebuildTextures: imagesChanged, rebuildPrepared: preparedChanged)
    }
}

/// Application coordinator owning lifecycle, display/window tracking, metal presentation loop,
/// power governance, IPC wiring, and delegating simulation/interaction/persistence/menus to V3 coordinators.
final class AppDelegate: NSObject, NSApplicationDelegate {
    let displays = DisplayManager()
    let tracker = WindowTracker()
    let layers = LayerManager()
    let settingsStore: SettingsStore
    let performance = PerformanceMonitor()
    lazy var ipc = IPCServer()
    let lock = NSRecursiveLock()

    private var simulation: BalloonSimulationCoordinator!
    private let interaction = BalloonInteractionCoordinator()
    private lazy var persistence = BalloonPersistenceCoordinator()
    private let menus = BalloonMenuCoordinator()
    private let screenshotUIMonitor = ScreenshotUIMonitor()

    var router: InputRouter { interaction.router }
    var statusItem: NSStatusItem? { menus.statusItem }
    var settingsWindow: SettingsWindowController? { menus.settingsWindow }

    var latestObstacles = ObstacleSnapshot.empty
    var latestSnapshot: WorldSnapshot?
    private var previousAppSettings: AppSettings?
    private var settingsObserver: NSObjectProtocol?

    private var displayLink: CADisplayLink?
    private var frameLoopWatchdog: Timer?
    private var lastFrameTickAt: Double = ProcessInfo.processInfo.systemUptime
    private var lastRenderTime: Double = 0
    private var lastFrameInterval: Double = 1.0 / 60.0
    private var frameLoopStallCount = 0
    private var slowDownFactor = 1
    private var renderingSuspended = false
    private var lastMainRegion: BoardRect?

    private var loadedAssets: [BalloonMeshAsset] = []
    private(set) var registeredShapes: [BalloonShape] = BalloonShape.allCases
    private var registeredCustomShapeNames: [String: String] = [:]
    var customShapeStartupCandidates: [CustomShapeCandidateStore.Snapshot] = []
    private(set) var customShapeWorldAssetReferences: [String: CustomShapeWorldAssetReference] = [:]
    private var overlayRNG = RandomSource(seed: UInt64.random(in: UInt64.min...UInt64.max))

    private var powerState = PowerGovernor.State()
    private var currentPowerLevel: PowerLevel = .full
    private var currentPowerExplanation = "normal"
    private let thermalMonitor = ThermalPressureMonitor(temperatureSource: HIDTemperatureSource.shared)
    private var isOnBatteryPowerCached = false
    private var overlayHiddenForPowerSaving = false
    private var worldReleased = false {
        didSet { menus.syncSettingsWindowState() }
    }
    private var manualReleaseRequested = false
    private var performanceSuspendRequested = false
    private var startupBalloonsPending = false
    private var awaitingSpawnedBalloons = false
    private var pendingStartupCommands: [WorldCommand] = []
    private var screenCoveringWindows: [NSRect] = []
    private var pendingScreenChange: DispatchWorkItem?
    private var lastDisplayStateWrite: Date?
    private var displayStateWriteCount = 0
    private var healthCheckFrame = 0
    private var lastSyncedPaused: Bool?
    private var lastNoBalloons = false
    private var lastPublishedWindows: [WindowObstacle] = []

    @MainActor private var revisionAuthoringModel: CustomShapeDraftWizardModel?
    @MainActor private var revisionAuthoringBusy = false
    @MainActor private var revisionAuthoringStage = "idle"
    @MainActor private var revisionAuthoringError: String?
    @MainActor private lazy var applicationEnergySource = ApplicationEnergySourceController(
        ownBundleIdentifier: Bundle.main.bundleIdentifier ?? "")

    private struct DocumentOpen {
        let url: URL
        let sequence: Int
        let isPortableDraft: Bool
        var worldOnly: Bool = false
        var confirmedWorld: Bool = false
        var waitingWorldData: Data? = nil
        var waitingCurve: MaterialCurveLibrary? = nil
    }
    private(set) var currentScreenProbes: [ScreenProbe] = []
    private var lastAutoBalloonSizePercent: Double?
    private var documentOpens: [DocumentOpen] = []
    private var readyForDocumentOpen = false
    private var handlingDocumentOpen = false
    private var handlingCurveDocumentOpen = false

    let appVersion: String = {
        let info = Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String ?? "?"
        let build = info?["CFBundleVersion"] as? String ?? "?"
        return "v\(short) (\(build))"
    }()

    let buildRevision: String = {
        guard let url = Bundle.main.resourceURL?.appendingPathComponent("BuildInfo.txt"),
              let text = try? String(contentsOf: url, encoding: .utf8) else { return "dev" }
        for line in text.split(separator: "\n") where line.hasPrefix("revision=") {
            return String(line.dropFirst("revision=".count))
        }
        return "dev"
    }()

    private static let fullFrameRateRange = CAFrameRateRange(minimum: 30, maximum: 120, preferred: 60)
    private static let idleFrameRateRange = CAFrameRateRange(minimum: 1, maximum: 10, preferred: Float(PowerGovernor.idleDisplayHz))
    private static let thermalPollIntervalSeconds: TimeInterval = 5
    private static let powerSourcePollIntervalSeconds: TimeInterval = 5
    static let frameLoopStallSeconds: Double = 3.0
    private static let diagnosticArguments = [
        "--measure-tracking", "--render-bench", "--render-preview", "--lighting-preview", "--settings-preview",
        "--rope-preview", "--material-preview", "--pattern-stability", "--overlay-preview",
        "--overlay-stability", "--gravity-preview", "--puff-preview", "--power-bench", "--icon-render"
    ]

    override init() {
        self.settingsStore = SettingsStore.shared
        super.init()
        NotificationCenter.default.addObserver(self, selector: #selector(patternImageRestored),
                                               name: PatternImageLibrary.didRestore, object: nil)
    }

    // MARK: - Lifecycle

    func applicationDidFinishLaunching(_ notification: Notification) {
        let args = CommandLine.arguments
        if let idx = args.firstIndex(of: "--settings-preview") {
            NSApp.setActivationPolicy(.prohibited)
            let outDir = (idx + 1 < args.count) ? args[idx + 1] : "\(NSTemporaryDirectory())/balloonspace-settings-preview"
            Localization.current = settingsStore.settings.language
            SettingsPreview.run(outputDirectory: outDir)
            NSApp.terminate(nil)
            return
        }
        if args.contains(where: { Self.diagnosticArguments.contains($0) }) {
            NSApp.setActivationPolicy(.prohibited)
        }
        applyDisplaySelection()
        displays.refresh()
        backfillDefaultBalloonSize()
        applyDisplayScale()
        displays.refresh()
        lastMainRegion = displays.displays.first?.region.frame

        let s = settingsStore.settings
        // Sync saved language preference BEFORE constructing status/context menus so launch never resets to system!
        Localization.current = s.language
        previousAppSettings = s
        let sim = BalloonSimulationCoordinator(settings: s)
        self.simulation = sim
        sim.onSnapshotReady = { [weak self] snap in
            guard let self else { return }
            self.lock.lock()
            self.latestSnapshot = snap
            self.lock.unlock()
        }
        sim.onSnapshotPublished = { [weak self] snap in
            self?.handlePublishedSnapshot(snap)
        }
        if !LiquidReleaseBootstrap.isHeadless && !args.contains(where: { Self.diagnosticArguments.contains($0) }) {
            sim.setDisplayLinkDriven(true)
        }
        sim.onAllQuietChanged = { [weak self] quiet in
            guard let self else { return }
            self.powerState.allQuiet = quiet
            self.reevaluatePower()
        }
        sim.wakeSignalCallback = { [weak self] in
            DispatchQueue.main.async {
                guard let self else { return }
                self.powerState.allQuiet = false
                self.reevaluatePower()
            }
        }
        sim.registerRendererAssets(on: layers.renderer)
        loadCustomShapesIfPresent(into: sim)

        configureCallbacks()
        interaction.configure(
            layers: layers, displays: displays, settings: s,
            isPresented: { [weak self] in !(self?.worldReleased ?? false) && !(self?.renderingSuspended ?? false) },
            worldGeneration: { [weak sim] in sim?.worldGeneration ?? UUID() },
            allowsNewHold: { [weak self] in !(self?.currentSnapshot()?.isPaused ?? false) }
        )
        interaction.router.onMenuClosed = { [weak self] in
            guard let self else { return }
            self.interaction.updateClickThrough(layers: self.layers)
        }
        interaction.applySettings(s, headless: LiquidReleaseBootstrap.isHeadless)
        menus.configureContextMenu()
        menus.configureApplicationMenus(headless: LiquidReleaseBootstrap.isHeadless)

        if !LiquidReleaseBootstrap.isHeadless {
            layers.nativeShowDesktop(displays: displays)
            interaction.installMonitors(layers: layers)
            startTracking()
            rebuildDisplayLink()
            startMonitorsAndTimers()
        }

        applyOverlaySettings(previous: nil)
        applyLightingSettings()

        var initRNG = RandomSource(seed: UInt64.random(in: UInt64.min...UInt64.max))
        let initCmds = persistence.startupCommands(
            settings: s, availableShapes: availableShapes(),
            resolveDecor: { [weak self] shape in self?.resolveOverlayDecor(shape: shape) ?? .none },
            random: &initRNG
        )
        if !LiquidReleaseBootstrap.isHeadless && !initCmds.isEmpty {
            // Decision 164: wait for the first real WindowTracker snapshot before spawning startup balloons
            // so balloons do not spawn inside existing desktop windows.
            startupBalloonsPending = true
            pendingStartupCommands = initCmds
            sim.start(initialCommands: [], initialObstacles: currentObstacleSnapshot())
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { [weak self] in
                self?.releaseStartupBalloonsIfReady()
            }
        } else {
            if !initCmds.isEmpty { awaitingSpawnedBalloons = true }
            sim.start(initialCommands: initCmds, initialObstacles: currentObstacleSnapshot())
        }
        persistence.scheduleAutosave(interval: 60) { [weak self] in
            guard let self else { return (nil, []) }
            return (self.currentSnapshot(), self.currentObstacles().windows)
        }

        if !LiquidReleaseBootstrap.isHeadless {
            configurePerformanceMonitor()
            performance.start()
        }
        configureIPC()
        settingsObserver = NotificationCenter.default.addObserver(
            forName: SettingsStore.didChange, object: settingsStore, queue: .main
        ) { [weak self] _ in
            self?.settingsChanged()
        }

        readyForDocumentOpen = true
        drainDocumentOpens()
    }

    func applicationWillTerminate(_ notification: Notification) {
        persistence.stopAutosave()
        persistence.saveNow(snapshot: currentSnapshot(), windows: currentObstacles().windows)
        interaction.stop()
        tracker.stop()
        ipc.stop()
        displayLink?.invalidate()
        frameLoopWatchdog?.invalidate()
        performance.stop()
        simulation?.stop()
    }

    @MainActor
    func application(_ application: NSApplication, open urls: [URL]) {
        enqueueDocumentOpen(urls)
    }

    // MARK: - Snapshot & Simulation

    private func handlePublishedSnapshot(_ snapshot: WorldSnapshot) {
        lock.lock()
        latestSnapshot = snapshot
        lock.unlock()
        if !snapshot.balloons.isEmpty { awaitingSpawnedBalloons = false }
        let noBalloons = snapshot.balloons.isEmpty
            && !startupBalloonsPending
            && !awaitingSpawnedBalloons
            && !(simulation?.hasPendingCommands ?? false)
        powerState.noBalloons = noBalloons
        if noBalloons != lastNoBalloons {
            lastNoBalloons = noBalloons
            reevaluatePower()
        }
        if lastSyncedPaused != snapshot.isPaused {
            lastSyncedPaused = snapshot.isPaused
            menus.syncSettingsWindowState()
        }
    }

    private func currentObstacleSnapshot() -> ObstacleSnapshot {
        let windows = currentObstacles().windows
        return ObstacleSnapshot(displays: displays.regions, windows: windows)
    }

    func currentObstacles() -> ObstacleSnapshot {
        lock.lock(); defer { lock.unlock() }
        return latestObstacles
    }

    func currentSnapshot() -> WorldSnapshot? {
        simulation?.currentSnapshot() ?? {
            lock.lock(); defer { lock.unlock() }; return latestSnapshot
        }()
    }

    func currentCommandTargetSnapshot() -> WorldSnapshot? {
        currentSnapshot()
    }

    @discardableResult
    func enqueue(_ commands: [WorldCommand]) -> CommandSubmissionResult {
        guard let simulation, !worldReleased else { return .unavailable }
        return simulation.enqueue(commands)
    }

    func enqueueWithResult(_ commands: [WorldCommand]) -> CommandSubmissionResult {
        enqueue(commands)
    }

    func enqueueIPC(_ commands: [WorldCommand], worldGeneration expected: UUID? = nil) throws -> String {
        guard let simulation, !worldReleased else {
            throw IPCError("世界当前不可用，无法执行命令。")
        }
        if let expected, simulation.worldGeneration != expected {
            throw IPCError("当前世界已切换。")
        }
        _ = simulation.enqueue(commands)
        return "accepted"
    }

    // MARK: - Callbacks & Menus Wiring

    private func configureCallbacks() {
        interaction.readSnapshot = { [weak self] in self?.currentSnapshot() }
        interaction.readObstacles = { [weak self] in self?.currentObstacles() ?? .empty }
        interaction.enqueueCommands = { [weak self] cmds in _ = self?.enqueue(cmds) }
        interaction.colorLookup = { [weak self] id in
            self?.currentSnapshot()?.balloons.first(where: { $0.id == id })?.color
        }
        interaction.onWake = { [weak self] in
            self?.powerState.allQuiet = false
            self?.reevaluatePower()
        }
        interaction.onHotkey = { [weak self] action in self?.runHotkey(action) }
        interaction.onOpenContextMenu = { [weak self] id, selection, point, done in
            self?.menus.showContextMenu(id: id, selection: selection, at: point, onClose: done ?? {})
        }
        interaction.onOpenConnectionMenu = { [weak self] conn, scope, point, done in
            self?.menus.showConnectionMenu(conn, scope: scope, at: point, onClose: done ?? {})
        }

        menus.callbacks.snapshot = { [weak self] in self?.currentSnapshot() }
        menus.callbacks.windows = { [weak self] in self?.currentObstacles().windows ?? [] }
        menus.callbacks.settings = { [weak self] in self?.settingsStore.settings ?? AppSettings() }
        menus.callbacks.balloonColors = { [weak self] in self?.settingsStore.balloonColors ?? BalloonColor.presets }
        menus.callbacks.registeredShapes = { [weak self] in self?.registeredShapes ?? BalloonShape.allCases }
        menus.callbacks.availableShapes = { [weak self] in self?.availableShapes() ?? [.round] }
        menus.callbacks.registeredCustomShapeNames = { [weak self] in self?.registeredCustomShapeNames ?? [:] }
        menus.callbacks.meshAssetsByShape = { [weak self] in self?.meshAssetsByShape ?? [:] }
        menus.callbacks.onMenuVisibilityChanged = { [weak self] open in
            self?.layers.setMenuOverlayYield(open)
        }
        menus.contextMenu.onMenuTrackingChanged = { [weak self] open in
            self?.layers.setMenuOverlayYield(open)
        }
        screenshotUIMonitor.onChange = { [weak self] active in
            self?.layers.setCapturePickerYield(active)
        }
        if !LiquidReleaseBootstrap.isHeadless && !CommandLine.arguments.contains(where: { Self.diagnosticArguments.contains($0) }) {
            screenshotUIMonitor.start()
        }
        menus.callbacks.hotkeyTargets = { [weak self] selectedOnly in
            self?.interaction.hotkeyTargets(selectedOnly: selectedOnly) ?? []
        }
        menus.callbacks.enqueue = { [weak self] cmds in _ = self?.enqueue(cmds) }
        menus.callbacks.permitsCommand = { [weak self] cmd in
            self?.simulation?.permitsCommand(cmd) ?? true
        }
        menus.callbacks.setPaused = { [weak self] paused in self?.simulation?.setPaused(paused) }
        menus.callbacks.togglePause = { [weak self] in self?.simulation?.togglePaused() }
        menus.callbacks.mutateSettings = { [weak self] body in self?.settingsStore.update(body) }
        menus.callbacks.applyRenderingPreview = { [weak self] preview in self?.applyRenderingSliderPreview(preview) }
        menus.callbacks.restartRendering = { [weak self] in self?.renderFromSettings() }
        menus.callbacks.releaseAllResources = { [weak self] in self?.releaseAllResources() }
        menus.callbacks.startRendering = { [weak self] in self?.startRenderingFromRelease() }
        menus.callbacks.releaseEnergySource = { [weak self] in
            MainActor.assumeIsolated { self?.applicationEnergySource.releaseRetainedSourceManually() }
        }
        menus.callbacks.isWorldReleased = { [weak self] in self?.worldReleased ?? false }
        menus.callbacks.isMenuBarIconVisible = { [weak self] in self?.settingsStore.settings.showMenuBarIcon ?? true }
        menus.callbacks.isDockIconEnabled = { [weak self] in self?.settingsStore.settings.showDockIcon ?? true }
        menus.callbacks.usedDisplayScaleFallback = { [weak self] in self?.displays.usedFallbackScale ?? false }
        menus.callbacks.setOnScaleSourceChanged = { [weak self] cb in self?.displays.onScaleSourceChanged = cb }
        menus.callbacks.hotkeyConflicts = { [weak self] in self?.interaction.hotkeys.conflicts ?? [] }
        menus.callbacks.runHotkey = { [weak self] action in self?.runHotkey(action) }
        menus.callbacks.customGasSpecies = { [weak self] raw in self?.simulation?.productCustomGasSpecies(raw) }
        menus.callbacks.customGasEntries = { [weak self] in self?.simulation?.productCustomGasMenuEntries() ?? [] }
        menus.callbacks.pickCustomColor = { [weak self] id in self?.interaction.pickColor(for: id) }
        menus.callbacks.resolveDecor = { [weak self] shape in self?.resolveOverlayDecor(shape: shape) ?? .none }
        menus.callbacks.resolveDecorForSelection = { [weak self] shape, sel in
            self?.resolveOverlayDecor(shape: shape, selection: sel) ?? .none
        }
        menus.callbacks.randomBalloonCommand = { [weak self] in
            self?.randomBalloonCommand() ?? .addBalloon(shape: .round, color: .ice, decor: .none, count: 1)
        }
        menus.callbacks.randomColorBalloonCommand = { [weak self] shape in
            self?.randomColorBalloonCommand(shape: shape) ?? .addBalloon(shape: shape, color: .ice, decor: .none, count: 1)
        }
        menus.callbacks.spawnCommand = { [weak self] shape, color in
            .addBalloon(shape: shape, color: color, decor: self?.resolveOverlayDecor(shape: shape) ?? .none, count: 1)
        }
        menus.callbacks.customShapeStorageRoot = { [weak self] in
            self?.customShapeStorageRoot ?? NC7StableCheckpoint.rootURL.appendingPathComponent("custom-shapes", isDirectory: true)
        }
        menus.callbacks.useCustomShapeCandidate = { [weak self] snapshot in
            try MainActor.assumeIsolated { try self?.useCustomShapeCandidate(snapshot) }
        }
        menus.callbacks.onCustomShapeSaved = { [weak self] record in
            guard let self, self.customShapeWorldAssetReferences[record.id.rawValue] != nil else { return }
            self.registeredCustomShapeNames[record.id.rawValue] = record.displayName
            self.menus.syncSettingsWindowState()
        }
        menus.callbacks.enqueueDocumentOpens = { [weak self] urls in
            MainActor.assumeIsolated { self?.enqueueDocumentOpen(urls) }
        }
        menus.callbacks.saveWorldCopy = { [weak self] in self?.saveWorldCopy() }
        menus.callbacks.openWorldFile = { [weak self] in MainActor.assumeIsolated { self?.openWorldFile() } }
        menus.callbacks.requestAccessibility = { [weak self] in _ = WindowTracker.requestAccessibility(prompt: true); _ = self }
        menus.callbacks.quit = { NSApplication.shared.terminate(nil) }
        menus.callbacks.toWorldPoint = { [displays] point in displays.toWorld(point) }
        menus.callbacks.endpointToleranceMeters = { [interaction] in 6 * interaction.router.pointsToMeters }
        menus.callbacks.effectiveTimeScale = { [weak self] in
            guard let self else { return nil }
            return self.settingsStore.settings.timeScalePercent / 100.0
        }
        menus.callbacks.metricsSummaryText = { [weak self] in
            guard let self else { return "" }
            let count = self.currentSnapshot()?.balloons.count ?? 0
            let rate = self.performance.averageFrameRate.map { String(format: "%.0f fps", $0) } ?? "—"
            return String(format: L("%@ · %@ · %d只 · 物理 %@ · CPU %.0f%% · GPU %.0f%%"),
                          self.appVersion, self.buildRevision, count, rate, self.performance.cpuPercent, self.performance.gpuPercent)
        }
    }

    @objc func openSettings() {
        menus.openSettings()
    }

    func availableShapes() -> [BalloonShape] {
        let enabled = Set(settingsStore.enabledShapes)
        let usable = registeredShapes.filter { enabled.contains($0) }
        if !usable.isEmpty { return usable }
        if !registeredShapes.isEmpty { return registeredShapes }
        return [.round]
    }

    private var meshAssetsByShape: [String: BalloonMeshAsset] {
        var out: [String: BalloonMeshAsset] = [:]
        if let v2Assets = simulation?.registeredAssetsV2 {
            for (shape, assetV2) in v2Assets {
                out[shape] = assetV2.toLegacyAsset()
            }
        }
        for asset in loadedAssets {
            out[asset.shape] = asset
        }
        return out
    }

    private func randomBalloonCommand() -> WorldCommand {
        let shapes = availableShapes()
        return randomColorBalloonCommand(shape: shapes[Int.random(in: 0..<shapes.count)])
    }

    private func randomColorBalloonCommand(shape: BalloonShape) -> WorldCommand {
        let colors = settingsStore.balloonColors
        let color = colors.isEmpty ? BalloonColor.ice : colors[Int.random(in: 0..<colors.count)]
        return .addBalloon(shape: shape, color: color, decor: resolveOverlayDecor(shape: shape), count: 1)
    }

    func gasMenuSpecies(_ raw: String) -> GasSpecies? {
        simulation?.productCustomGasSpecies(raw) ?? GasSpecies(rawValue: raw)
    }

    func appearanceIPCWorldGeneration() -> UUID? {
        simulation?.worldGeneration
    }

    func refreshScreenProbeCache() {
        currentScreenProbes = sampleScreenProbes()
    }

    func resolveOverlayDecor(shape: BalloonShape, selection: OverlaySelection? = nil) -> BalloonDecor {
        let s = settingsStore.settings
        guard var config = s.shapeOverlays[shape.rawValue] else { return .none }
        if let selection { config.selection = selection }
        return OverlayResolver.resolve(shape: shape, config: config, library: s.patternImages, random: &overlayRNG)
    }

    func runHotkey(_ action: HotkeyAction) {
        func send(_ cmds: [WorldCommand]) { _ = enqueue(cmds) }
        func randomID() -> BalloonID? {
            let ids = interaction.hotkeyTargets(selectedOnly: false)
            return ids.isEmpty ? nil : ids[Int.random(in: 0..<ids.count)]
        }
        switch action {
        case .addRandomBalloon:
            send([randomBalloonCommand()])
        case .addSelectedCountBalloons:
            let s = settingsStore.settings
            let count = min(max(s.defaultBalloonCount, 1), s.maxBalloonCount)
            send((0..<count).map { _ in randomBalloonCommand() })
        case .removeRandomBalloon:
            if let id = randomID() { send([.removeBalloon(id: id)]) }
        case .removeSelectedBalloons:
            send(interaction.hotkeyTargets(selectedOnly: true).map { .removeBalloon(id: $0) })
        case .inflateRandomOnce:
            if let id = randomID() { send([.inflate(id: id, mode: .once, cursor: nil)]) }
        case .inflateSelectedOnce:
            send(interaction.hotkeyTargets(selectedOnly: true).map { .inflate(id: $0, mode: .once, cursor: nil) })
        case .inflateSelectedToStandard:
            send(interaction.hotkeyTargets(selectedOnly: true).map { .inflate(id: $0, mode: .fillToStandard, cursor: nil) })
        case .inflateAllToStandard:
            send(interaction.hotkeyTargets(selectedOnly: false).map { .inflate(id: $0, mode: .fillToStandard, cursor: nil) })
        case .inflateRandomToMax:
            if let id = randomID() { send([.inflate(id: id, mode: .toMax, cursor: nil)]) }
        case .inflateSelectedToMax:
            send(interaction.hotkeyTargets(selectedOnly: true).map { .inflate(id: $0, mode: .toMax, cursor: nil) })
        case .inflateAllToMax:
            send(interaction.hotkeyTargets(selectedOnly: false).map { .inflate(id: $0, mode: .toMax, cursor: nil) })
        case .deflateRandomOnce:
            if let id = randomID() { send([.inflate(id: id, mode: .deflateOnce, cursor: nil)]) }
        case .deflateSelectedOnce:
            send(interaction.hotkeyTargets(selectedOnly: true).map { .inflate(id: $0, mode: .deflateOnce, cursor: nil) })
        case .connectSelected:
            let ids = interaction.hotkeyTargets(selectedOnly: true)
            if let command = ConnectionInteractionRequest.connectPair(ids, in: currentSnapshot()) {
                send([command])
            }
        case .bindSelectedForever:
            let ids = interaction.hotkeyTargets(selectedOnly: true)
            if ids.count > 1 { send([.bindForever(ids: ids)]) }
        case .disconnectAll, .disconnectAllBalloonToBalloon, .disconnectAllBalloonToWindow:
            let kinds: ConnectionKinds
            switch action {
            case .disconnectAllBalloonToBalloon: kinds = .rubberBandBalloon
            case .disconnectAllBalloonToWindow: kinds = .rubberBandWindow
            default: kinds = .all
            }
            send([.disconnect(ids: interaction.hotkeyTargets(selectedOnly: false), kinds: kinds)])
        case .openRandomNozzle:
            if let id = randomID() { send([.openNozzle(id: id)]) }
        case .openSelectedNozzle:
            send(interaction.hotkeyTargets(selectedOnly: true).map { .openNozzle(id: $0) })
        case .openAllNozzles:
            send(interaction.hotkeyTargets(selectedOnly: false).map { .openNozzle(id: $0) })
        case .autoInflateRandom:
            if let id = randomID() { send([.autoInflate(id: id, on: true)]) }
        case .autoInflateSelected:
            send(interaction.hotkeyTargets(selectedOnly: true).map { .autoInflate(id: $0, on: true) })
        case .autoInflateAll:
            send(interaction.hotkeyTargets(selectedOnly: false).map { .autoInflate(id: $0, on: true) })
        }
    }

    // MARK: - Window Tracking & Display Loop

    private func trackerMode() -> WindowTracker.Mode {
        WindowTracker.Mode(rawValue: settingsStore.settings.trackingMode.rawValue) ?? .auto
    }

    private func releaseStartupBalloonsIfReady() {
        guard startupBalloonsPending, !worldReleased else { return }
        let cmds = pendingStartupCommands
        pendingStartupCommands = []
        startupBalloonsPending = false
        if !cmds.isEmpty {
            awaitingSpawnedBalloons = true
            _ = simulation?.enqueue(cmds)
        }
        powerState.allQuiet = false
        powerState.noBalloons = false
        powerState.fullscreenCovered = false
        simulation?.wake()
        layers.invalidateFrameCache()
        reevaluatePower()
        interaction.updateClickThrough(layers: layers)
    }

    private func startTracking() {
        tracker.captureHz = Double(settingsStore.settings.captureHz)
        tracker.boundsInsetPoints = CGFloat(settingsStore.settings.windowBoundsInset)
        tracker.filter = settingsStore.settings.windowObstacleFilter
        tracker.pointsToMeters = { [displays] rect in displays.toWorld(rect) }
        tracker.displayRegions = { [displays] in displays.regions }
        tracker.screenProbes = { [weak self] in
            self?.refreshScreenProbeCache()
            return self?.currentScreenProbes ?? []
        }
        refreshScreenProbeCache()
        tracker.onPointerWindowsUpdate = { [weak self] value in
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                guard self.layers.updatePointerWindows(value) else { return }
                self.layers.updateClickThrough(at: NSEvent.mouseLocation)
            }
        }
        tracker.onScreenCoveringWindowsUpdate = { [weak self] value in
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.screenCoveringWindows = value
                self.reevaluatePower()
            }
        }
        tracker.onUpdate = { [weak self] obstacles, _ in
            guard let self else { return }
            let combined = ObstacleSnapshot(displays: self.displays.regions, windows: obstacles.windows)
            self.lock.lock()
            let windowsChanged = SimulationPowerCadence.windowGeometryChanged(self.lastPublishedWindows, combined.windows)
            if windowsChanged { self.lastPublishedWindows = combined.windows }
            self.latestObstacles = combined
            let needStartup = self.startupBalloonsPending
            self.lock.unlock()
            self.simulation?.updateObstacles(combined)
            if windowsChanged || needStartup {
                DispatchQueue.main.async {
                    self.layers.windows = combined.windows
                    self.releaseStartupBalloonsIfReady()
                }
            }
        }
        tracker.start(mode: trackerMode())
    }

    private func startMonitorsAndTimers() {
        NotificationCenter.default.addObserver(self, selector: #selector(screensChangedNotification),
                                               name: NSApplication.didChangeScreenParametersNotification, object: nil)
        let ws = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.activeSpaceDidChangeNotification,
                     NSWorkspace.screensDidSleepNotification,
                     NSWorkspace.screensDidWakeNotification,
                     NSWorkspace.sessionDidResignActiveNotification,
                     NSWorkspace.sessionDidBecomeActiveNotification] {
            ws.addObserver(self, selector: #selector(systemLifecycleChanged(_:)), name: name, object: nil)
        }
        Timer.scheduledTimer(withTimeInterval: Self.thermalPollIntervalSeconds, repeats: true) { [weak self] _ in
            self?.reevaluatePower()
        }
        isOnBatteryPowerCached = Self.isOnBatteryPower()
        Timer.scheduledTimer(withTimeInterval: Self.powerSourcePollIntervalSeconds, repeats: true) { [weak self] _ in
            guard let self else { return }
            let onBattery = Self.isOnBatteryPower()
            if onBattery != self.isOnBatteryPowerCached {
                self.isOnBatteryPowerCached = onBattery
                self.reevaluatePower()
            }
        }
        frameLoopWatchdog = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            self?.checkFrameLoopWatchdog()
        }
    }

    @objc private func systemLifecycleChanged(_ note: Notification) {
        guard Thread.isMainThread else {
            DispatchQueue.main.async { [weak self] in self?.systemLifecycleChanged(note) }
            return
        }
        switch note.name {
        case NSWorkspace.activeSpaceDidChangeNotification:
            if layers.nativeDesktopRequested, !layers.isOnActiveSpace, router.isActive {
                interaction.cancelCurrentInteraction(layers: layers)
            }
            layers.updatePointerWindows(.unavailable(at: ProcessInfo.processInfo.systemUptime))
            if layers.nativeDesktopVisible && layers.debugSurfaceReport.count > 0 {
                powerState.spaceHidden = !layers.isOnActiveSpace
            }
        case NSWorkspace.screensDidSleepNotification:
            powerState.displayAsleep = true
            interaction.cancelCurrentInteraction(layers: layers)
        case NSWorkspace.screensDidWakeNotification:
            powerState.displayAsleep = false
        case NSWorkspace.sessionDidResignActiveNotification:
            powerState.systemAsleep = true
            interaction.cancelCurrentInteraction(layers: layers)
        case NSWorkspace.sessionDidBecomeActiveNotification:
            powerState.systemAsleep = false
        default:
            return
        }
        reevaluatePower()
    }

    @objc private func screensChangedNotification() {
        pendingScreenChange?.cancel()
        let item = DispatchWorkItem { [weak self] in self?.screensChanged() }
        pendingScreenChange = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15, execute: item)
    }

    private func screensChanged() {
        interaction.cancelCurrentInteraction(layers: layers)
        let oldRegion = lastMainRegion
        applyDisplaySelection()
        displays.refresh()
        backfillDefaultBalloonSize()
        applyDisplayScale()
        displays.refresh()
        interaction.syncDisplayScale(displays: displays)
        tracker.resetVelocityHistory()
        simulation?.markObstacleDiscontinuity()
        simulation?.updateObstacles(currentObstacleSnapshot())
        if let oldRegion, let newRegion = displays.displays.first?.region.frame, oldRegion != newRegion {
            lastMainRegion = newRegion
        }
        if !LiquidReleaseBootstrap.isHeadless && !worldReleased {
            layers.rebuild(displays: displays)
            rebuildDisplayLink()
        }
    }

    @objc private func frameTick(_ link: CADisplayLink) {
        layers.tickFuturePressure()
        lastFrameTickAt = ProcessInfo.processInfo.systemUptime
        let now = lastFrameTickAt
        let renderFPS = currentPowerLevel == .reduced ? settingsStore.settings.energySavingReducedRenderFPS
                                                      : settingsStore.settings.maxRenderFPS
        let displayHz = max(30, Int(round(1.0 / max(link.duration, 1.0 / 240.0))))
        // Never self-drop a vsync tick when targeting native display refresh rate (e.g. 60 fps on 60 Hz display);
        // previously `now - lastRenderTime < minInterval * 0.85` dropped the next vsync frame whenever a single
        // mouseDragged event delayed a tick by >2.5 ms! Only throttle when intentionally running below displayHz.
        if slowDownFactor > 1 || renderFPS < displayHz {
            let minInterval = Double(slowDownFactor) / Double(max(renderFPS, 1))
            if now - lastRenderTime < minInterval * 0.75 { return }
        }
        if lastRenderTime > 0 { lastFrameInterval = now - lastRenderTime }
        lastRenderTime = now

        lock.lock()
        layers.windows = latestObstacles.windows
        let snapshot = latestSnapshot
        lock.unlock()

        // Double-buffered vsync pipelining: kick next physics step N+1 on `simQueue` immediately while
        // the main thread + Metal GPU present ready snapshot N (zero clock beat, locked 60 fps).
        simulation?.stepAsyncFromDisplayLink()

        interaction.updateClickThrough(layers: layers)
        interaction.router.reconcileMarquee()
        if !renderingSuspended, let snapshot {
            layers.render(snapshot, displays: displays, requireOffscreen: false)
        }
        checkDisplayHealth()
    }

    private func rebuildDisplayLink() {
        displayLink?.invalidate()
        let screen = NSScreen.main ?? NSScreen.screens.first
        let link = screen?.displayLink(target: self, selector: #selector(frameTick(_:)))
        link?.preferredFrameRateRange = frameRateRange(for: currentPowerLevel)
        link?.add(to: .main, forMode: .common)
        link?.isPaused = currentPowerLevel >= .frozen
        displayLink = link
        lastFrameTickAt = ProcessInfo.processInfo.systemUptime
        lastRenderTime = 0
    }

    private func frameRateRange(for level: PowerLevel) -> CAFrameRateRange {
        switch level {
        case .idle: return Self.idleFrameRateRange
        case .reduced:
            let fps = Float(max(settingsStore.settings.energySavingReducedRenderFPS, 1))
            return CAFrameRateRange(minimum: 1, maximum: fps, preferred: fps)
        default:
            let fps = Float(min(max(settingsStore.settings.maxRenderFPS, 1), 120))
            return CAFrameRateRange(minimum: min(30, fps), maximum: fps, preferred: fps)
        }
    }

    static func frameLoopStalled(level: PowerLevel, secondsSinceLastTick: Double,
                                 threshold: Double = AppDelegate.frameLoopStallSeconds) -> Bool {
        guard level < .frozen else { return false }
        return secondsSinceLastTick > threshold
    }

    private func checkFrameLoopWatchdog() {
        let idle = ProcessInfo.processInfo.systemUptime - lastFrameTickAt
        guard Self.frameLoopStalled(level: currentPowerLevel, secondsSinceLastTick: idle) else { return }
        frameLoopStallCount += 1
        layers.releaseClickCapture()
        rebuildDisplayLink()
        if frameLoopStallCount <= 3 {
            writeDisplayState(reason: "帧循环停摆，已重建CADisplayLink")
        }
    }

    private func renderFromSettings() {
        if worldReleased {
            startRenderingFromRelease()
            return
        }
        restartRendering()
    }

    @objc func restartRendering() {
        if worldReleased {
            startRenderingFromRelease()
            return
        }
        manualReleaseRequested = false
        performanceSuspendRequested = false
        renderingSuspended = false
        slowDownFactor = 1
        powerState.allQuiet = false
        powerState.spaceHidden = false
        powerState.fullscreenCovered = false
        refreshScreenProbeCache()
        applyDisplaySelection()
        displays.refresh()
        backfillDefaultBalloonSize()
        applyDisplayScale()
        displays.refresh()
        interaction.syncDisplayScale(displays: displays)
        if !LiquidReleaseBootstrap.isHeadless {
            layers.rebuild(displays: displays)
            layers.invalidateFrameCache()
            rebuildDisplayLink()
            interaction.updateClickThrough(layers: layers)
        }
        simulation?.setPaused(false)
        simulation?.wake()
        reevaluatePower()
        performance.reset()
        menus.syncSettingsWindowState()
    }

    @objc private func releaseAllResources() {
        persistence.saveNow(snapshot: currentSnapshot(), windows: currentObstacles().windows)
        manualReleaseRequested = true
        worldReleased = true
        renderingSuspended = true
        startupBalloonsPending = false
        awaitingSpawnedBalloons = false
        pendingStartupCommands = []
        displayLink?.invalidate()
        displayLink = nil
        performance.stop()
        tracker.stop()
        simulation?.stop()
        if !LiquidReleaseBootstrap.isHeadless {
            layers.nativeHideDesktop()
        }
        reevaluatePower()
        menus.syncSettingsWindowState()
    }

    @objc private func startRenderingFromRelease() {
        manualReleaseRequested = false
        performanceSuspendRequested = false
        renderingSuspended = false
        worldReleased = false
        powerState.allQuiet = false
        powerState.noBalloons = false
        powerState.spaceHidden = false
        powerState.fullscreenCovered = false
        slowDownFactor = 1
        refreshScreenProbeCache()
        applyDisplaySelection()
        displays.refresh()
        backfillDefaultBalloonSize()
        applyDisplayScale()
        displays.refresh()
        interaction.syncDisplayScale(displays: displays)
        if !LiquidReleaseBootstrap.isHeadless {
            layers.nativeShowDesktop(displays: displays)
            startTracking()
            rebuildDisplayLink()
        }
        let existingCount = currentSnapshot()?.balloons.count ?? 0
        if existingCount == 0 {
            var initRNG = RandomSource(seed: UInt64.random(in: UInt64.min...UInt64.max))
            let initCmds = persistence.startupCommands(
                settings: settingsStore.settings, availableShapes: availableShapes(),
                resolveDecor: { [weak self] shape in self?.resolveOverlayDecor(shape: shape) ?? .none },
                random: &initRNG
            )
            if !LiquidReleaseBootstrap.isHeadless && !initCmds.isEmpty {
                startupBalloonsPending = true
                pendingStartupCommands = initCmds
                simulation?.start(initialCommands: [.resume], initialObstacles: currentObstacleSnapshot())
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { [weak self] in
                    self?.releaseStartupBalloonsIfReady()
                }
            } else {
                if !initCmds.isEmpty { awaitingSpawnedBalloons = true }
                simulation?.start(initialCommands: [.resume] + initCmds, initialObstacles: currentObstacleSnapshot())
            }
        } else {
            simulation?.start(initialCommands: [.resume], initialObstacles: currentObstacleSnapshot())
        }
        simulation?.setPaused(false)
        simulation?.wake()
        reevaluatePower()
        if !LiquidReleaseBootstrap.isHeadless {
            configurePerformanceMonitor()
            performance.start()
        }
        performance.reset()
        menus.syncSettingsWindowState()
    }

    private func evaluateFullscreenCovered() -> Bool {
        guard !worldReleased, !startupBalloonsPending, !awaitingSpawnedBalloons, !screenCoveringWindows.isEmpty else { return false }
        let snap = currentSnapshot()
        let balloons = (snap?.balloons ?? []).map {
            FullscreenPauseEvaluator.BalloonOnScreen(
                centroid: Vector2(x: Double($0.areaCentroid.x), y: Double($0.areaCentroid.y)),
                layer: $0.layer
            )
        }
        let worldCovering = screenCoveringWindows.map { displays.toWorld($0) }
        guard !displays.displays.isEmpty else { return false }
        return displays.displays.allSatisfy { disp in
            let visPts = currentScreenProbes.first(where: { $0.displayID == disp.id })?.visibleFrame ?? disp.frame
            let screen = FullscreenPauseEvaluator.Screen(
                frame: disp.region.frame,
                visibleFrame: displays.toWorld(visPts)
            )
            return FullscreenPauseEvaluator.screenQualifiesForPause(
                screen: screen, normalWindowFrames: worldCovering, balloons: balloons
            )
        }
    }

    private func configurePerformanceMonitor() {
        performance.settings = { [weak self] in self?.settingsStore.settings ?? AppSettings() }
        performance.cadenceSample = { [weak self] in
            (self?.worldReleased ?? true) ? nil : self?.simulation?.cadenceCounter.read()
        }
        performance.gpuSample = { [weak self] in
            guard let self, let gpu = self.layers.renderer?.lastGPUSeconds else { return nil }
            return (gpu, self.lastFrameInterval)
        }
        performance.sampled = { [weak self] in self?.menus.updateMetricsTitle() }
        performance.overloadChanged = { [weak self] overloaded in
            self?.simulation?.setOverloaded(overloaded)
        }
        performance.isSlowedDown = { [weak self] in (self?.slowDownFactor ?? 1) > 1 }
        performance.recoverSlowDown = { [weak self] in
            guard let self, self.slowDownFactor > 1 else { return }
            self.slowDownFactor = max(1, self.slowDownFactor / 2)
            self.simulation?.applyPower(level: self.currentPowerLevel, slowDown: self.slowDownFactor)
        }
        performance.performAction = { [weak self] action in
            self?.applyPerformanceAction(action)
        }
    }

    static func resolvedPerformanceAction(_ action: PerformanceAction) -> PerformanceAction {
        switch action {
        case .pause, .suspendRender:
            // Never auto-pause or auto-suspend an active user session; fall back to gentle slowdown.
            return .slowDown
        case .slowDown, .quit, .none:
            return action
        }
    }

    func applyPerformanceAction(_ action: PerformanceAction) {
        switch Self.resolvedPerformanceAction(action) {
        case .slowDown:
            slowDownFactor = min(8, slowDownFactor * 2)
            simulation?.applyPower(level: currentPowerLevel, slowDown: slowDownFactor)
        case .quit:
            NSApplication.shared.terminate(nil)
        case .none, .pause, .suspendRender:
            break
        }
    }

    // MARK: - Power & Settings

    private func reevaluatePower() {
        let s = settingsStore.settings
        powerState.manualRelease = manualReleaseRequested
        powerState.performanceSuspend = false
        if startupBalloonsPending || awaitingSpawnedBalloons || (simulation?.hasPendingCommands == true) {
            powerState.noBalloons = false
        }
        powerState.fullscreenCovered = evaluateFullscreenCovered()
        powerState.energySavingManual = s.energySavingModeManualEnabled
        powerState.energySavingLowPower = s.energySavingModeLowPowerEnabled && ProcessInfo.processInfo.isLowPowerModeEnabled
        powerState.energySavingBattery = s.energySavingModeOnBatteryEnabled && isOnBatteryPowerCached
        powerState.energySavingBehaviorLevel = s.energySavingBehavior.powerLevel
        powerState.noBalloonsSavingEnabled = s.idlePowerSavingEnabled && s.powerSavingNoBalloonsEnabled
        powerState.screenLockSavingEnabled = s.idlePowerSavingEnabled && s.powerSavingScreenLockEnabled
        powerState.quietMotionSavingEnabled = s.idlePowerSavingEnabled && s.powerSavingQuietMotionEnabled
        powerState.spaceHiddenSavingEnabled = s.idlePowerSavingEnabled && s.powerSavingSpaceHiddenEnabled
        powerState.fullscreenSavingEnabled = s.idlePowerSavingEnabled && s.powerSavingFullscreenEnabled
        let decision = PowerGovernor.evaluate(powerState)
        let prevLevel = currentPowerLevel
        currentPowerLevel = decision.level
        currentPowerExplanation = decision.explanation
        if prevLevel != decision.level {
            simulation?.applyPower(level: decision.level, slowDown: slowDownFactor)
            let hide = decision.level == .frozenHidden
            if hide != overlayHiddenForPowerSaving {
                overlayHiddenForPowerSaving = hide
                layers.setOverlayHidden(hide)
            }
            displayLink?.preferredFrameRateRange = frameRateRange(for: decision.level)
            displayLink?.isPaused = decision.level >= .frozen
            layers.powerLevel = decision.level
        }
    }

    private func settingsChanged() {
        let previous = previousAppSettings
        let current = settingsStore.settings
        previousAppSettings = current

        applyDisplaySelection()
        displays.refresh()
        backfillDefaultBalloonSize()
        applyDisplayScale()
        displays.refresh()
        interaction.syncDisplayScale(displays: displays)
        interaction.applySettings(current, headless: LiquidReleaseBootstrap.isHeadless)
        menus.applyAppearanceSettings(current, headless: LiquidReleaseBootstrap.isHeadless)
        applyOverlaySettings(previous: previous)
        applyLightingSettings()
        tracker.boundsInsetPoints = CGFloat(current.windowBoundsInset)
        tracker.filter = current.windowObstacleFilter
        if previous?.trackingMode != current.trackingMode || previous?.captureHz != current.captureHz {
            tracker.captureHz = Double(current.captureHz)
            if !LiquidReleaseBootstrap.isHeadless && !worldReleased {
                tracker.start(mode: trackerMode())
            }
        }
        simulation?.applySettings(current, replacing: previous)
        layers.invalidateFrameCache()
        if !LiquidReleaseBootstrap.isHeadless && !worldReleased {
            layers.rebuild(displays: displays)
            rebuildDisplayLink()
        }
        reevaluatePower()
    }

    private func applyDisplaySelection() {
        let s = settingsStore.settings
        displays.mainOnly = s.mainDisplayOnly
        displays.mode = Self.effectiveBoundaryMode(s)
        displays.selectedDisplayIDs = s.selectedDisplayIDs
    }

    static func effectiveBoundaryMode(_ s: AppSettings) -> BoundaryMode {
        s.mainDisplayOnly ? .hard : s.multiDisplayMode
    }

    var effectivePhysicsSettings: PhysicsSettings {
        NC7AppliedSettings(settings: settingsStore.settings).physics
    }

    private func applyOverlaySettings(previous: AppSettings?) {
        let s = settingsStore.settings
        applyOverlaySliders(s)
        OverlayResolver.defaultMaxLayers = s.maxOverlayLayers
        guard let renderer = layers.renderer else { return }
        let decision = OverlaySettingsSync.decide(previous: previous, current: s)
        if decision.rebuildTextures { renderer.setPatternImages(s.patternImages) }
        if decision.rebuildPrepared { renderer.setShapeOverlays(s.shapeOverlays, images: s.patternImages, colorPresets: s.colors) }
    }

    private func applyOverlaySliders(_ s: AppSettings) {
        BalloonRenderer.patternCurvature = Float(s.patternCurvature)
        BalloonRenderer.overlayInkCoverage = Float(s.overlayInkCoverage)
        BalloonRenderer.overlayStretchFade = Float(s.overlayStretchFade)
    }

    private func applyRenderingSliderPreview(_ s: AppSettings) {
        applyOverlaySliders(s)
        applyLightingSettings(s)
        layers.invalidateFrameCache()
    }

    @objc private func patternImageRestored() {
        guard Thread.isMainThread else {
            DispatchQueue.main.async { [weak self] in self?.patternImageRestored() }
            return
        }
        applyOverlaySettings(previous: nil)
        layers.invalidateFrameCache()
    }

    private func applyLightingSettings(_ preview: AppSettings? = nil) {
        let s = preview ?? settingsStore.settings
        layers.renderer?.liquidSurfaceVisible = s.liquidSurfaceVisible
        let lightingOn = s.lightingEnabled
        layers.renderer?.interBalloonLightingEnabled = lightingOn
        layers.renderer?.lightingGain = lightingOn ? Float(s.lightingGain) : 0
        layers.renderer?.specularGain = Float(s.specularGain)
        layers.renderer?.maxLightsPerBalloon = lightingOn ? s.maxLightsPerBalloon : 0
        layers.windowLightColorMultiplier = s.windowLightingMultiplier
        layers.windowsAsLightSources = lightingOn && s.windowsAsLightSources
        layers.windowLighting = lightingOn && s.windowLighting
        layers.edrHighlightsEnabled = s.edrHighlightsEnabled
        layers.sparkleHighlightsEnabled = s.sparkleHighlightsEnabled
    }

    /// 判断 `defaultBalloonSizePercent` 是否为自动回填值（未由用户手动输入）：
    /// 设置界面数字框固定按 2 位小数提交，因此小数超过 2 位（如 16" MBP 的 `7.737111%`、4K 屏的 `3.4818%`）
    /// 或与常见标准屏宽的自动回填值一致的数值，均视为自动跟踪值，跨屏切换或重启时自动按当前屏逻辑点宽重算。
    static func isAutoBackfilledPercent(_ value: Double) -> Bool {
        if value <= 0 { return true }
        let twoDecFrac = abs(value - (value * 100.0).rounded() / 100.0)
        if twoDecFrac > 1e-4 { return true }
        let commonLogicalWidths: [Double] = [1280, 1440, 1470, 1512, 1680, 1728, 1800, 1920, 2056, 2560, 3008, 3024, 3440, 3456, 3840, 5120]
        return commonLogicalWidths.contains { w in
            abs(value - SettingsStore.defaultBalloonSizePercent(screenWidthPoints: w, screenWidthMillimeters: 0)) < 1e-4
        }
    }

    private func backfillDefaultBalloonSize() {
        let current = settingsStore.settings.defaultBalloonSizePercent
        let isAutoTracked = (lastAutoBalloonSizePercent.map { abs(current - $0) < 1e-4 } ?? false)
            || Self.isAutoBackfilledPercent(current)
        let effectiveCurrent = isAutoTracked ? 0 : current
        guard let percent = Self.backfillPercent(current: effectiveCurrent,
                                                screenWidthPoints: displays.mainScreenWidthPoints,
                                                screenWidthMillimeters: displays.mainScreenWidthMillimeters)
        else { return }
        lastAutoBalloonSizePercent = percent
        if abs(current - percent) > 1e-6 {
            settingsStore.update { $0.defaultBalloonSizePercent = percent }
        }
    }

    static func backfillPercent(current: Double, screenWidthPoints: Double, screenWidthMillimeters: Double) -> Double? {
        guard current <= 0, screenWidthPoints > 0 else { return nil }
        return SettingsStore.defaultBalloonSizePercent(screenWidthPoints: screenWidthPoints,
                                                       screenWidthMillimeters: screenWidthMillimeters)
    }

    static func displayScale(percent: Double, screenWidthPoints: Double, screenWidthMillimeters: Double) -> Double? {
        let baseline = SettingsStore.baselineBalloonSizePercent(screenWidthPoints: screenWidthPoints,
                                                                screenWidthMillimeters: screenWidthMillimeters)
        guard baseline > 0, percent > 0 else { return nil }
        return (1.0 / 8.0) * (percent / baseline)
    }

    static func routerPointsToMeters(pointsPerMeter: Double) -> Double {
        1.0 / max(pointsPerMeter, 1e-9)
    }

    private func applyDisplayScale() {
        let percent = settingsStore.settings.defaultBalloonSizePercent
        displays.defaultBalloonSizePercent = percent
        guard let scale = Self.displayScale(percent: percent,
                                            screenWidthPoints: displays.mainScreenWidthPoints,
                                            screenWidthMillimeters: displays.mainScreenWidthMillimeters)
        else { return }
        displays.displayScale = scale
    }

    static func scheduledStepElapsed(_ elapsed: Double, slowDownFactor: Int, idleFixedStep: Bool) -> Double {
        let scaled = performanceAdjustedElapsed(elapsed, slowDownFactor: slowDownFactor)
        return idleFixedStep ? scaled : min(scaled, 4.0 / 240.0)
    }

    static func performanceAdjustedElapsed(_ elapsed: Double, slowDownFactor: Int) -> Double {
        guard elapsed.isFinite, elapsed > 0 else { return 0 }
        return elapsed / Double(max(slowDownFactor, 1))
    }

    private static func isOnBatteryPower() -> Bool {
        guard let blob = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let sources = IOPSCopyPowerSourcesList(blob)?.takeRetainedValue() as? [CFTypeRef] else { return false }
        for source in sources {
            if let desc = IOPSGetPowerSourceDescription(blob, source)?.takeUnretainedValue() as? [String: AnyObject],
               let state = desc[kIOPSPowerSourceStateKey] as? String {
                return state == kIOPSBatteryPowerValue
            }
        }
        return false
    }

    static func statusBarIcon() -> NSImage? {
        BalloonMenuCoordinator.statusBarIcon()
    }

    static func unknownInteractiveArgument(in arguments: [String]) -> String? {
        let supported: Set<String> = ["--debug-menu"]
        return arguments.dropFirst().first { $0.hasPrefix("--") && !supported.contains($0) }
    }

    // MARK: - Diagnostics & IPC Metrics

    private func sampleScreenProbes() -> [ScreenProbe] {
        NSScreen.screens.map { screen in
            let num = (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.intValue ?? 0
            return ScreenProbe(displayID: num, frame: screen.frame, visibleFrame: screen.visibleFrame,
                               backingScaleFactor: Double(screen.backingScaleFactor))
        }
    }

    private var expectedDisplayScale: Double? {
        Self.displayScale(percent: settingsStore.settings.defaultBalloonSizePercent,
                          screenWidthPoints: displays.mainScreenWidthPoints,
                          screenWidthMillimeters: displays.mainScreenWidthMillimeters)
    }

    func captureDisplayState(reason: String) -> DisplayStateSnapshot {
        let snapshot = currentSnapshot()
        let windowCount = currentObstacles().windows.count
        return DisplayDiagnostics.capture(
            reason: reason, displays: displays, layers: layers, snapshot: snapshot,
            settings: settingsStore.settings, boundaryMode: effectivePhysicsSettings.boundaryMode,
            renderingSuspended: renderingSuspended, trackedWindowCount: windowCount,
            appVersion: appVersion, buildRevision: buildRevision, expectedDisplayScale: expectedDisplayScale,
            frameLoop: (level: currentPowerLevel,
                        secondsSinceLastTick: ProcessInfo.processInfo.systemUptime - lastFrameTickAt,
                        hasLink: displayLink != nil,
                        linkPaused: displayLink?.isPaused ?? false,
                        stallCount: frameLoopStallCount)
        )
    }

    @discardableResult
    func writeDisplayState(reason: String) -> (url: URL?, anomalies: [DisplayAnomaly]) {
        let snapshot = captureDisplayState(reason: reason)
        let anomalies = DisplayDiagnostics.analyze(snapshot)
        let url = DisplayDiagnostics.write(snapshot, anomalies: anomalies)
        lastDisplayStateWrite = Date()
        displayStateWriteCount += 1
        return (url, anomalies)
    }

    private func checkDisplayHealth() {
        healthCheckFrame += 1
        guard healthCheckFrame % 60 == 0, displayStateWriteCount < 20 else { return }
        if let last = lastDisplayStateWrite, Date().timeIntervalSince(last) < 30 { return }
        let snap = captureDisplayState(reason: "health-check")
        let anomalies = DisplayDiagnostics.analyze(snap)
        if anomalies.contains(where: { $0.severity == .fatal }) {
            _ = DisplayDiagnostics.write(snap, anomalies: anomalies)
            lastDisplayStateWrite = Date()
            displayStateWriteCount += 1
        }
    }

    func currentStatusBarDiagnostics() -> [String: IPCValue] {
        menus.statusBarDiagnostics().mapValues { value in
            switch value {
            case let b as Bool: return .bool(b)
            case let d as Double: return .number(d)
            case let i as Int: return .number(Double(i))
            case let s as String: return .string(s)
            default: return .null
            }
        }
    }

    func currentDockBackgroundDiagnostics() throws -> IPCValue {
        let data = try JSONSerialization.data(withJSONObject: tracker.currentDockDiagnostics)
        return try JSONDecoder().decode(IPCValue.self, from: data)
    }

    func currentFrameCadenceDiagnostics() -> FrameCadenceDiagnosticsSnapshot {
        let now = CACurrentMediaTime()
        return FrameCadenceDiagnosticsSnapshot(
            enabled: FrameCadenceDiagnostics.enabled,
            sampledHostTime: now,
            environmentVariable: FrameCadenceDiagnostics.environmentVariable,
            surfaces: FrameCadenceDiagnostics.enabled ? layers.presentationCadenceDiagnostics(now: now) : [],
            physics: nil
        )
    }

    func currentPowerPingFields() -> (level: String, explanation: String, displayLinkPaused: Bool,
                                      slowDownFactor: Int, frameStatistics: String?) {
        (currentPowerLevel.description, currentPowerExplanation,
         displayLink?.isPaused ?? false, slowDownFactor, menus.callbacks.metricsSummaryText())
    }

    var performanceCPUPercent: Double { performance.cpuPercent }
    var performanceGPUPercent: Double { performance.gpuPercent }

    // MARK: - World Files & Custom Shapes

    private var customShapeStorageRoot: URL {
        NC7StableCheckpoint.rootURL.appendingPathComponent("custom-shapes", isDirectory: true)
    }

    private func loadCustomShapesIfPresent(into sim: BalloonSimulationCoordinator) {
        let selected: [CustomShapeCandidateStore.Snapshot] = (try? CustomShapeSelectedAssetsStore(root: customShapeStorageRoot).loadSelected()) ?? []
        var custom = CustomShapeStartupAssetCollection.Loaded(assets: [], references: [:])
        for snapshot in selected + customShapeStartupCandidates {
            if let next = try? CustomShapeStartupAssetCollection.load(
                baseAssets: custom.assets, snapshots: [snapshot],
                registerAsset: { [layers] asset in layers.register(asset: asset) }
            ) {
                custom = next
            }
        }
        customShapeWorldAssetReferences = custom.references
        loadedAssets = custom.assets
        registeredCustomShapeNames = customShapeSettingsNames()
    }

    private func customShapeSettingsNames() -> [String: String] {
        guard !customShapeWorldAssetReferences.isEmpty else { return [:] }
        let store = CustomShapeStore(root: customShapeStorageRoot)
        let recovered = (try? CustomShapeSelectedAssetsStore(root: customShapeStorageRoot).loadRecoveredNames()) ?? [:]
        var names: [String: String] = [:]
        for raw in customShapeWorldAssetReferences.keys {
            names[raw] = recovered[raw]
            if let id = CustomShapeID(rawValue: raw), let draft = try? store.loadDraft(id: id) {
                names[raw] = draft.record.displayName
            }
        }
        return names
    }

    @MainActor
    private func useCustomShapeCandidate(_ snapshot: CustomShapeCandidateStore.Snapshot) throws {
        guard CustomShapeAuthoringProvider.availableInProfile else {
            throw CustomShapeError.invalidInput("此构建配置不支持自定义 SVG 形状。")
        }
        let m = snapshot.bundle.manifest
        let merged = try CustomShapeStartupAssetCollection.load(baseAssets: loadedAssets, snapshots: [snapshot], registerAsset: { _ in })
        guard let asset = merged.assets.first(where: { $0.shape == m.id.rawValue }),
              let shape = BalloonShape(rawValue: asset.shape) else { throw CustomShapeError.conflict }
        layers.register(asset: asset)
        loadedAssets = merged.assets
        customShapeWorldAssetReferences.merge(merged.references) { _, new in new }
        registeredCustomShapeNames = customShapeSettingsNames()
        menus.syncSettingsWindowState()
        try CustomShapeSelectedAssetsStore(root: customShapeStorageRoot).select(snapshot)
        simulation?.registerCustomAsset(asset, renderer: layers.renderer)
        let color = settingsStore.balloonColors.first ?? .rose
        _ = enqueue([.addBalloon(shape: shape, color: color, decor: resolveOverlayDecor(shape: shape), count: 1)])
    }

    @objc private func saveWorldCopy() {
        guard let snapshot = currentSnapshot() else { return }
        let panel = NSSavePanel()
        panel.title = L("另存世界副本…")
        panel.allowedContentTypes = [BalloonPersistenceCoordinator.worldFileType]
        panel.nameFieldStringValue = "BalloonSpace." + BalloonWorldFile.fileExtension
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let archive = BalloonPersistenceCoordinator.archive(from: snapshot, windows: currentObstacles().windows)
        if let data = try? JSONEncoder().encode(archive) {
            try? BalloonWorldFile.write(data, to: url, protecting: LiquidReleaseBootstrap.dataRoot)
        }
    }

    @MainActor @objc private func openWorldFile() {
        let panel = NSOpenPanel()
        panel.title = L("打开世界存档…")
        panel.allowedContentTypes = [BalloonPersistenceCoordinator.worldFileType, .json]
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let seq = menus.portableOpenSelection.receive(isPortableDraft: false)
        documentOpens.append(DocumentOpen(url: url, sequence: seq, isPortableDraft: false, worldOnly: true))
        drainDocumentOpens()
    }

    @MainActor
    private func enqueueDocumentOpen(_ urls: [URL]) {
        guard !LiquidReleaseBootstrap.isHeadless else { return }
        let files = urls.map { (url: $0, isDraft: BalloonSpaceOpenDocument.hasPortableDraftSuffix($0)) }
        let seq = menus.portableOpenSelection.receive(isPortableDraft: files.contains { $0.isDraft })
        documentOpens.append(contentsOf: files.map {
            DocumentOpen(url: $0.url, sequence: seq, isPortableDraft: $0.isDraft)
        })
        drainDocumentOpens()
    }

    private func drainDocumentOpens() {
        guard readyForDocumentOpen, !handlingDocumentOpen, !documentOpens.isEmpty else { return }
        handlingDocumentOpen = true
        Task { @MainActor [weak self] in
            guard let self else { return }
            defer { self.handlingDocumentOpen = false }
            while let req = self.documentOpens.first {
                self.documentOpens.removeFirst()
                do {
                    let doc = try BalloonSpaceOpenDocument.read(req.url, worldOnly: req.worldOnly)
                    switch doc {
                    case .world(let data):
                        if let archive = try? JSONDecoder().decode(WorldSessionArchive.self, from: data) {
                            let cmds = BalloonPersistenceCoordinator.restoreCommands(
                                from: archive, limit: self.settingsStore.settings.maxBalloonCount)
                            self.simulation?.replaceWorld(with: cmds, obstacles: self.currentObstacleSnapshot())
                        }
                    case .materialCurves(let library):
                        self.openSettings()
                        self.menus.settingsWindow?.model.showsMaterialCurveLibrary = true
                        _ = await self.menus.settingsWindow?.model.materialCurveLibrarySession
                            .waitForExternalImportDecision(library, activationSeconds: 15)
                    case .shapeDraft(let draft):
                        self.menus.openCustomShapeDrafts()
                        if let ctrl = self.menus.customShapeDraftsWindow {
                            try await ctrl.openPortableDraft(draft, request: req.sequence)
                        }
                    }
                } catch {
                    NSLog("BalloonSpace failed to open %@: %@", req.url.path, String(describing: error))
                }
            }
        }
    }
}
