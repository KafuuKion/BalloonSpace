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

    static func sameRenderInputs(_ a: [PatternImage], _ b: [PatternImage]) -> Bool {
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

    var simulation: BalloonSimulationCoordinator!
    let interaction = BalloonInteractionCoordinator()
    private lazy var persistence = BalloonPersistenceCoordinator()
    let menus = BalloonMenuCoordinator()
    let screenshotUIMonitor = ScreenshotUIMonitor()

    var router: InputRouter { interaction.router }
    var statusItem: NSStatusItem? { menus.statusItem }
    var settingsWindow: SettingsWindowController? { menus.settingsWindow }

    var latestObstacles = ObstacleSnapshot.empty
    var latestSnapshot: WorldSnapshot?
    var previousAppSettings: AppSettings?
    var settingsObserver: NSObjectProtocol?

    var displayLink: CADisplayLink?
    var frameLoopWatchdog: Timer?
    var lastFrameTickAt: Double = ProcessInfo.processInfo.systemUptime
    var lastRenderTime: Double = 0
    var lastFrameInterval: Double = 1.0 / 60.0
    var frameLoopStallCount = 0
    var slowDownFactor = 1
    var renderingSuspended = false
    var lastMainRegion: BoardRect?
    var lastDisplayRegions: [DisplayRegion] = []
    var autoReleasedForPowerSaving = false

    var loadedAssets: [BalloonMeshAsset] = []
    var registeredShapes: [BalloonShape] {
        BalloonShape.allCases + loadedAssets.compactMap { BalloonShape(rawValue: $0.shape) }.filter(\.isCustom)
    }
    var registeredCustomShapeNames: [String: String] = [:]
    var customShapeStartupCandidates: [CustomShapeCandidateStore.Snapshot] = []
    var customShapeWorldAssetReferences: [String: CustomShapeWorldAssetReference] = [:]
    var overlayRNG = RandomSource(seed: UInt64.random(in: UInt64.min...UInt64.max))

    var powerState = PowerGovernor.State()
    var currentPowerLevel: PowerLevel = .full
    var currentPowerExplanation = "normal"
    var thermalMonitor = ThermalPressureMonitor(temperatureSource: HIDTemperatureSource.shared)
    var isOnBatteryPowerCached = false
    var overlayHiddenForPowerSaving = false
    var worldReleased = false {
        didSet { menus.syncSettingsWindowState() }
    }
    var manualReleaseRequested = false
    var performanceSuspendRequested = false
    private var deferredStartup: [WorldCommand]?
    var pendingStartupCommands: [WorldCommand]? {
        get { lock.withLock { deferredStartup } }
        set { lock.withLock { deferredStartup = newValue } }
    }
    var startupBalloonsPending: Bool { pendingStartupCommands != nil }
    var awaitingSpawnedBalloons = false
    var screenCoveringWindows: [NSRect] = []
    var pendingScreenChange: DispatchWorkItem?
    var lastDisplayStateWrite: Date?
    var displayStateWriteCount = 0
    var healthCheckFrame = 0
    var lastSyncedPaused: Bool?
    var lastNoBalloons = false
    var lastPublishedWindows: [WindowObstacle] = []

    @MainActor var revisionAuthoringModel: CustomShapeDraftWizardModel?
    @MainActor var revisionAuthoringBusy = false
    @MainActor var revisionAuthoringStage = "idle"
    @MainActor var revisionAuthoringError: String?
    @MainActor lazy var applicationEnergySource = ApplicationEnergySourceController(
        ownBundleIdentifier: Bundle.main.bundleIdentifier ?? "")
    @MainActor lazy var updateChecker = UpdateChecker()

    struct DocumentOpen {
        let url: URL
        let sequence: Int
        let isPortableDraft: Bool
        var worldOnly: Bool = false
        var confirmedWorld: Bool = false
        var waitingWorldData: Data? = nil
        var waitingCurve: MaterialCurveLibrary? = nil
    }
    var currentScreenProbes: [ScreenProbe] = []
    var lastAutoBalloonSizePercent: Double?
    var documentOpens: [DocumentOpen] = []
    var readyForDocumentOpen = false
    var handlingDocumentOpen = false
    var handlingCurveDocumentOpen = false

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

    static let fullFrameRateRange = CAFrameRateRange(minimum: 30, maximum: 120, preferred: 60)
    static let idleFrameRateRange = CAFrameRateRange(minimum: 1, maximum: 10, preferred: Float(PowerGovernor.idleDisplayHz))
    static let thermalPollIntervalSeconds: TimeInterval = 5
    static let powerSourcePollIntervalSeconds: TimeInterval = 5
    static let frameLoopStallSeconds: Double = 3.0
    static let diagnosticArguments = [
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
        lastDisplayRegions = displays.regions
        lastMainRegion = DisplayManager.mainRegion(of: lastDisplayRegions)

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
            layers.onPressureOutput = { [weak self] balloonID, output in
                self?.handlePressureOutput(target: balloonID, output: output)
            }
            layers.nativeShowDesktop(displays: displays)
            interaction.installMonitors(layers: layers)
            startTracking()
            rebuildDisplayLink()
            startMonitorsAndTimers()
            MainActor.assumeIsolated {
                self.thermalMonitor.policy = self.settingsStore.powerPolicy
                self.applicationEnergySource.onChange = { [weak self] active, retained in
                    guard let self else { return }
                    self.powerState.energySavingApplications = active
                    if self.settingsStore.settings.applicationEnergySourceRetained != retained {
                        self.settingsStore.update { $0.applicationEnergySourceRetained = retained }
                    }
                    self.reevaluatePower()
                }
                self.applicationEnergySource.start(settings: s)
                self.restorePersistedPressureCalibrationIfNeeded()
                self.updateChecker.checkIfDue(enabled: s.autoCheckUpdates)
            }
        }

        applyOverlaySettings(previous: nil)
        applyLightingSettings()

        var initRNG = RandomSource(seed: UInt64.random(in: UInt64.min...UInt64.max))
        let initCmds = persistence.startupCommands(
            settings: s, availableShapes: availableShapes(),
            resolveDecor: { [weak self] shape in self?.resolveOverlayDecor(shape: shape) ?? .none },
            random: &initRNG
        )
        if !LiquidReleaseBootstrap.isHeadless && initCmds.contains(where: PowerGovernor.isSpawnCommand) {
            // Decision 164: wait for the first real WindowTracker snapshot before spawning startup balloons
            // so balloons do not spawn inside existing desktop windows.
            pendingStartupCommands = initCmds
            sim.start(initialCommands: [], initialObstacles: currentObstacleSnapshot())
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { [weak self] in
                self?.releaseStartupBalloonsIfReady()
            }
        } else {
            awaitingSpawnedBalloons = initCmds.contains(where: PowerGovernor.isSpawnCommand)
            sim.start(initialCommands: initCmds, initialObstacles: currentObstacleSnapshot())
        }
        persistence.scheduleAutosave(interval: 60) { [weak self] in
            guard let self else { return (nil, []) }
            return (self.snapshotForAutosave(), self.currentObstacles().windows)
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

    // While startup is deferred the first empty frame is only a placeholder.
    // A settled, intentionally empty world is a valid save.
    func snapshotForAutosave() -> WorldSnapshot? {
        guard !worldReleased, !startupBalloonsPending else { return nil }
        let snapshot = currentSnapshot()
        if awaitingSpawnedBalloons && snapshot?.balloons.isEmpty == true { return nil }
        return snapshot
    }

    func applicationWillTerminate(_ notification: Notification) {
        persistence.stopAutosave()
        persistence.saveNow(snapshot: snapshotForAutosave(), windows: currentObstacles().windows)
        MainActor.assumeIsolated { applicationEnergySource.stop() }
        screenshotUIMonitor.stop()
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

    func handlePublishedSnapshot(_ snapshot: WorldSnapshot) {
        lock.lock()
        if latestSnapshot == nil || snapshot.tick >= (latestSnapshot?.tick ?? 0) {
            latestSnapshot = snapshot
        }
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

    func currentObstacleSnapshot() -> ObstacleSnapshot {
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

    func configureCallbacks() {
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
        menus.callbacks.preparePressureCalibration = { [weak self] in
            MainActor.assumeIsolated { self?.prepareFuturePressureCalibration() }
        }
        menus.callbacks.checkForUpdates = { [weak self] in
            MainActor.assumeIsolated { self?.updateChecker.check(interactive: true) }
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

    var meshAssetsByShape: [String: BalloonMeshAsset] {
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

    func randomBalloonCommand() -> WorldCommand {
        let shapes = availableShapes()
        return randomColorBalloonCommand(shape: shapes[Int.random(in: 0..<shapes.count)])
    }

    func randomColorBalloonCommand(shape: BalloonShape) -> WorldCommand {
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
        precondition(Thread.isMainThread, "NSScreen.screens must only be sampled on the main thread")
        let probes = sampleScreenProbes()
        lock.lock()
        currentScreenProbes = probes
        lock.unlock()
    }

    func cachedScreenProbes() -> [ScreenProbe] {
        lock.lock()
        defer { lock.unlock() }
        return currentScreenProbes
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

    func trackerMode() -> WindowTracker.Mode {
        WindowTracker.Mode(rawValue: settingsStore.settings.trackingMode.rawValue) ?? .auto
    }

    func releaseStartupBalloonsIfReady() {
        guard let cmds = pendingStartupCommands, !worldReleased else { return }
        pendingStartupCommands = nil
        awaitingSpawnedBalloons = cmds.contains(where: PowerGovernor.isSpawnCommand)
        _ = simulation?.enqueue(cmds)
        powerState.allQuiet = false
        powerState.noBalloons = false
        powerState.fullscreenCovered = false
        simulation?.wake()
        layers.invalidateFrameCache()
        reevaluatePower()
        interaction.updateClickThrough(layers: layers)
    }

    func startTracking() {
        tracker.captureHz = Double(settingsStore.settings.captureHz)
        tracker.boundsInsetPoints = CGFloat(settingsStore.settings.windowBoundsInset)
        tracker.filter = settingsStore.settings.windowObstacleFilter
        tracker.pointsToMeters = { [displays] rect in displays.toWorld(rect) }
        tracker.displayRegions = { [displays] in displays.regions }
        tracker.screenProbes = { [weak self] in
            self?.cachedScreenProbes() ?? []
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

    func startMonitorsAndTimers() {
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
        let dnc = DistributedNotificationCenter.default()
        dnc.addObserver(self, selector: #selector(screenLockChanged(_:)),
                        name: Notification.Name("com.apple.screenIsLocked"), object: nil)
        dnc.addObserver(self, selector: #selector(screenLockChanged(_:)),
                        name: Notification.Name("com.apple.screenIsUnlocked"), object: nil)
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

    @objc func systemLifecycleChanged(_ note: Notification) {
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

    @objc func screenLockChanged(_ note: Notification) {
        guard Thread.isMainThread else {
            DispatchQueue.main.async { [weak self] in self?.screenLockChanged(note) }
            return
        }
        let locked = note.name.rawValue == "com.apple.screenIsLocked"
        powerState.screenLocked = locked
        if locked {
            interaction.cancelCurrentInteraction(layers: layers)
        }
        reevaluatePower()
    }

    @objc func screensChangedNotification() {
        pendingScreenChange?.cancel()
        let item = DispatchWorkItem { [weak self] in self?.screensChanged() }
        pendingScreenChange = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15, execute: item)
    }

    func screensChanged() {
        interaction.cancelCurrentInteraction(layers: layers)
        let oldRegions = lastDisplayRegions
        refreshScreenProbeCache()
        applyDisplaySelection()
        displays.refresh()
        backfillDefaultBalloonSize()
        applyDisplayScale()
        displays.refresh()
        interaction.syncDisplayScale(displays: displays)
        tracker.resetVelocityHistory()
        simulation?.markObstacleDiscontinuity()
        simulation?.updateObstacles(currentObstacleSnapshot())
        let newRegions = displays.regions
        if !oldRegions.isEmpty && !newRegions.isEmpty {
            let changed = oldRegions.count != newRegions.count || zip(oldRegions, newRegions).contains { a, b in
                a.id != b.id || !DisplayManager.regionsEquivalent(a.frame, b.frame)
            }
            if changed {
                _ = enqueue([.remapDisplayRegions(from: oldRegions, to: newRegions)])
            }
        }
        lastDisplayRegions = newRegions
        lastMainRegion = DisplayManager.mainRegion(of: newRegions)
        if !LiquidReleaseBootstrap.isHeadless && !worldReleased {
            layers.rebuild(displays: displays)
            MainActor.assumeIsolated { restorePersistedPressureCalibrationIfNeeded() }
            rebuildDisplayLink()
        }
    }

    @objc func frameTick(_ link: CADisplayLink) {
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

    func rebuildDisplayLink() {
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

    func frameRateRange(for level: PowerLevel) -> CAFrameRateRange {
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

    func checkFrameLoopWatchdog() {
        let idle = ProcessInfo.processInfo.systemUptime - lastFrameTickAt
        guard Self.frameLoopStalled(level: currentPowerLevel, secondsSinceLastTick: idle) else { return }
        frameLoopStallCount += 1
        layers.releaseClickCapture()
        rebuildDisplayLink()
        if frameLoopStallCount <= 3 {
            writeDisplayState(reason: "帧循环停摆，已重建CADisplayLink")
        }
    }

    func renderFromSettings() {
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
            MainActor.assumeIsolated { restorePersistedPressureCalibrationIfNeeded() }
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

    @objc func releaseAllResources() {
        persistence.saveNow(snapshot: snapshotForAutosave(), windows: currentObstacles().windows)
        manualReleaseRequested = true
        autoReleasedForPowerSaving = false
        worldReleased = true
        renderingSuspended = true
        pendingStartupCommands = nil
        awaitingSpawnedBalloons = false
        displayLink?.invalidate()
        displayLink = nil
        screenshotUIMonitor.stop()
        performance.stop()
        tracker.stop()
        simulation?.stop()
        if !LiquidReleaseBootstrap.isHeadless {
            layers.nativeHideDesktop()
        }
        reevaluatePower()
        menus.syncSettingsWindowState()
    }

    func enterAutoPowerRelease() {
        guard !autoReleasedForPowerSaving else { return }
        persistence.saveNow(snapshot: snapshotForAutosave(), windows: currentObstacles().windows)
        autoReleasedForPowerSaving = true
        worldReleased = true
        renderingSuspended = true
        displayLink?.invalidate()
        displayLink = nil
        screenshotUIMonitor.stop()
        performance.stop()
        tracker.stop()
        simulation?.stop()
        if !LiquidReleaseBootstrap.isHeadless {
            layers.nativeHideDesktop()
        }
        menus.syncSettingsWindowState()
    }

    func exitAutoPowerRelease() {
        guard autoReleasedForPowerSaving, !manualReleaseRequested else { return }
        autoReleasedForPowerSaving = false
        startRenderingFromRelease()
    }

    @objc func startRenderingFromRelease() {
        manualReleaseRequested = false
        autoReleasedForPowerSaving = false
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
        lastDisplayRegions = displays.regions
        lastMainRegion = DisplayManager.mainRegion(of: lastDisplayRegions)
        interaction.syncDisplayScale(displays: displays)
        if !LiquidReleaseBootstrap.isHeadless {
            layers.nativeShowDesktop(displays: displays)
            MainActor.assumeIsolated { restorePersistedPressureCalibrationIfNeeded() }
            screenshotUIMonitor.start()
            startTracking()
            rebuildDisplayLink()
        }
        let existing = currentSnapshot()?.balloons ?? []
        if existing.isEmpty || settingsStore.settings.resetCountOnLaunch {
            // Release follows the launch preference even when the stopped coordinator
            // still holds its last frame. Clear old bodies before any deferred births.
            let resume: [WorldCommand] = [.resume] + existing.map { .removeBalloon(id: $0.id) }
            var initRNG = RandomSource(seed: UInt64.random(in: UInt64.min...UInt64.max))
            let initCmds = persistence.startupCommands(
                settings: settingsStore.settings, availableShapes: availableShapes(),
                resolveDecor: { [weak self] shape in self?.resolveOverlayDecor(shape: shape) ?? .none },
                random: &initRNG
            )
            if !LiquidReleaseBootstrap.isHeadless && initCmds.contains(where: PowerGovernor.isSpawnCommand) {
                pendingStartupCommands = initCmds
                simulation?.start(initialCommands: resume, initialObstacles: currentObstacleSnapshot())
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { [weak self] in
                    self?.releaseStartupBalloonsIfReady()
                }
            } else {
                awaitingSpawnedBalloons = initCmds.contains(where: PowerGovernor.isSpawnCommand)
                simulation?.start(initialCommands: resume + initCmds, initialObstacles: currentObstacleSnapshot())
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

    func evaluateFullscreenCovered() -> Bool {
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
        let probes = cachedScreenProbes()
        return displays.displays.allSatisfy { disp in
            let visPts = probes.first(where: { $0.displayID == disp.id })?.visibleFrame ?? disp.frame
            let screen = FullscreenPauseEvaluator.Screen(
                frame: disp.region.frame,
                visibleFrame: displays.toWorld(visPts)
            )
            return FullscreenPauseEvaluator.screenQualifiesForPause(
                screen: screen, normalWindowFrames: worldCovering, balloons: balloons
            )
        }
    }

    func configurePerformanceMonitor() {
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

}
