import AppKit
import BalloonCore
import BalloonMeshKit
import BalloonSolverV3
import IOKit.ps
import QuartzCore
import UniformTypeIdentifiers


extension AppDelegate {
    // MARK: - Power & Settings

    func reevaluatePower() {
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
        powerState.energySavingApplications = MainActor.assumeIsolated { applicationEnergySource.isActive }
        powerState.energySavingBehaviorLevel = s.energySavingBehavior.powerLevel
        powerState.applicationEnergySavingBehaviorLevel = s.applicationEnergySavingBehavior.powerLevel
        thermalMonitor.policy = settingsStore.powerPolicy
        powerState.thermalSustained = thermalMonitor.observe(
            state: ProcessInfo.processInfo.thermalState,
            now: ProcessInfo.processInfo.systemUptime
        )
        powerState.noBalloonsSavingEnabled = s.idlePowerSavingEnabled && s.powerSavingNoBalloonsEnabled
        powerState.screenLockSavingEnabled = s.idlePowerSavingEnabled && s.powerSavingScreenLockEnabled
        powerState.quietMotionSavingEnabled = s.idlePowerSavingEnabled && s.powerSavingQuietMotionEnabled
        powerState.spaceHiddenSavingEnabled = s.idlePowerSavingEnabled && s.powerSavingSpaceHiddenEnabled
        powerState.fullscreenSavingEnabled = s.idlePowerSavingEnabled && s.powerSavingFullscreenEnabled
        let decision = PowerGovernor.evaluate(powerState)
        let prevLevel = currentPowerLevel
        currentPowerLevel = decision.level
        currentPowerExplanation = decision.explanation
        if decision.level == .released && !manualReleaseRequested && !autoReleasedForPowerSaving {
            enterAutoPowerRelease()
            return
        }
        if decision.level < .released && autoReleasedForPowerSaving && !manualReleaseRequested {
            exitAutoPowerRelease()
            return
        }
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

    func settingsChanged() {
        let previous = previousAppSettings
        let current = settingsStore.settings
        previousAppSettings = current

        let displayTopologyChanged = previous == nil
            || previous?.mainDisplayOnly != current.mainDisplayOnly
            || previous?.multiDisplayMode != current.multiDisplayMode
            || previous?.selectedDisplayIDs != current.selectedDisplayIDs
            || previous?.defaultBalloonSizePercent != current.defaultBalloonSizePercent
            || previous?.edrHighlightsEnabled != current.edrHighlightsEnabled
        let cadenceChanged = previous == nil
            || previous?.maxRenderFPS != current.maxRenderFPS
            || previous?.physicsHz != current.physicsHz

        if displayTopologyChanged {
            applyDisplaySelection()
            displays.refresh()
            backfillDefaultBalloonSize()
            applyDisplayScale()
            displays.refresh()
            lastDisplayRegions = displays.regions
            lastMainRegion = DisplayManager.mainRegion(of: lastDisplayRegions)
            interaction.syncDisplayScale(displays: displays)
        }
        interaction.applySettings(current, headless: LiquidReleaseBootstrap.isHeadless)
        menus.applyAppearanceSettings(current, headless: LiquidReleaseBootstrap.isHeadless)
        applyOverlaySettings(previous: previous)
        applyLightingSettings()
        thermalMonitor.policy = settingsStore.powerPolicy
        MainActor.assumeIsolated { applicationEnergySource.configure(settings: current) }
        tracker.boundsInsetPoints = CGFloat(current.windowBoundsInset)
        tracker.filter = current.windowObstacleFilter
        if previous?.captureHz != current.captureHz {
            tracker.captureHz = Double(current.captureHz)
            if !LiquidReleaseBootstrap.isHeadless && !worldReleased {
                tracker.start(mode: trackerMode())
            }
        }
        simulation?.applySettings(current, replacing: previous)
        layers.invalidateFrameCache()
        if !LiquidReleaseBootstrap.isHeadless && !worldReleased {
            if displayTopologyChanged {
                layers.rebuild(displays: displays)
                MainActor.assumeIsolated { restorePersistedPressureCalibrationIfNeeded() }
            }
            if displayTopologyChanged || cadenceChanged {
                rebuildDisplayLink()
            }
        }
        reevaluatePower()
    }

    func applyDisplaySelection() {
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

    func applyOverlaySettings(previous: AppSettings?) {
        let s = settingsStore.settings
        applyOverlaySliders(s)
        OverlayResolver.defaultMaxLayers = s.maxOverlayLayers
        guard let renderer = layers.renderer else { return }
        let decision = OverlaySettingsSync.decide(previous: previous, current: s)
        if decision.rebuildTextures { renderer.setPatternImages(s.patternImages) }
        if decision.rebuildPrepared { renderer.setShapeOverlays(s.shapeOverlays, images: s.patternImages, colorPresets: s.colors) }
    }

    func applyOverlaySliders(_ s: AppSettings) {
        BalloonRenderer.patternCurvature = Float(s.patternCurvature)
        BalloonRenderer.overlayInkCoverage = Float(s.overlayInkCoverage)
        BalloonRenderer.overlayStretchFade = Float(s.overlayStretchFade)
    }

    func applyRenderingSliderPreview(_ s: AppSettings) {
        applyOverlaySliders(s)
        applyLightingSettings(s)
        layers.invalidateFrameCache()
    }

    @objc func patternImageRestored() {
        guard Thread.isMainThread else {
            DispatchQueue.main.async { [weak self] in self?.patternImageRestored() }
            return
        }
        applyOverlaySettings(previous: nil)
        layers.invalidateFrameCache()
    }

    func applyLightingSettings(_ preview: AppSettings? = nil) {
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

    func backfillDefaultBalloonSize() {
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

    func applyDisplayScale() {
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

    static func isOnBatteryPower() -> Bool {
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

    func sampleScreenProbes() -> [ScreenProbe] {
        NSScreen.screens.map { screen in
            let num = (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.intValue ?? 0
            return ScreenProbe(displayID: num, frame: screen.frame, visibleFrame: screen.visibleFrame,
                               backingScaleFactor: Double(screen.backingScaleFactor))
        }
    }

    var expectedDisplayScale: Double? {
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

    func checkDisplayHealth() {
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

    var customShapeStorageRoot: URL {
        NC7StableCheckpoint.rootURL.appendingPathComponent("custom-shapes", isDirectory: true)
    }

    func loadCustomShapesIfPresent(into sim: BalloonSimulationCoordinator) {
        let selected: [CustomShapeCandidateStore.Snapshot] = (try? CustomShapeSelectedAssetsStore(root: customShapeStorageRoot).loadSelected()) ?? []
        var custom = CustomShapeStartupAssetCollection.Loaded(assets: [], references: [:])
        for snapshot in selected + customShapeStartupCandidates {
            if let next = try? CustomShapeStartupAssetCollection.load(
                baseAssets: custom.assets, snapshots: [snapshot],
                registerAsset: { _ in }
            ) {
                if let v2 = CustomShapeAuthoringProvider.assetV2(from: snapshot) {
                    sim.registerCustomAssetV2(v2, renderer: layers.renderer)
                } else if let legacy = next.assets.first(where: { $0.shape == snapshot.bundle.manifest.id.rawValue }) {
                    sim.registerCustomAsset(legacy, renderer: layers.renderer)
                }
                custom = .init(assets: next.assets, references: custom.references.merging(next.references) { old, _ in old })
            }
        }
        layers.invalidateFrameCache()
        customShapeWorldAssetReferences = custom.references
        loadedAssets = custom.assets
        registeredCustomShapeNames = customShapeSettingsNames()
    }

    func customShapeSettingsNames() -> [String: String] {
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
    func useCustomShapeCandidate(_ snapshot: CustomShapeCandidateStore.Snapshot) throws {
        guard let simulation, !worldReleased else { throw CustomShapeError.unavailable([]) }
        guard (currentSnapshot()?.balloons.count ?? 0) < settingsStore.settings.maxBalloonCount else {
            throw CustomShapeError.invalidInput("已达到气球数量上限。请先移除气球或调高上限。")
        }
        let m = snapshot.bundle.manifest
        guard CustomShapeAuthoringProvider.validationReport(from: snapshot) != nil,
              let v2 = CustomShapeAuthoringProvider.assetV2(from: snapshot) else {
            throw CustomShapeError.integrity("候选的V3网格或检查记录无法验证，请重新生成。")
        }
        let merged = try CustomShapeStartupAssetCollection.load(baseAssets: loadedAssets, snapshots: [snapshot], registerAsset: { _ in })
        guard let asset = merged.assets.first(where: { $0.shape == m.id.rawValue }),
              let shape = BalloonShape(rawValue: asset.shape) else { throw CustomShapeError.conflict }
        try CustomShapeSelectedAssetsStore(root: customShapeStorageRoot).select(snapshot)
        simulation.registerCustomAssetV2(v2, renderer: layers.renderer)
        layers.invalidateFrameCache()
        loadedAssets = merged.assets
        customShapeWorldAssetReferences.merge(merged.references) { _, new in new }
        registeredCustomShapeNames = customShapeSettingsNames()
        menus.syncSettingsWindowState()
        let color = settingsStore.balloonColors.first ?? .rose
        _ = enqueue([.addBalloon(shape: shape, color: color, decor: resolveOverlayDecor(shape: shape), count: 1)])
    }

    @objc func saveWorldCopy() {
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

    @MainActor @objc func openWorldFile() {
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
    func enqueueDocumentOpen(_ urls: [URL]) {
        guard !LiquidReleaseBootstrap.isHeadless else { return }
        let files = urls.map { (url: $0, isDraft: BalloonSpaceOpenDocument.hasPortableDraftSuffix($0)) }
        let seq = menus.portableOpenSelection.receive(isPortableDraft: files.contains { $0.isDraft })
        documentOpens.append(contentsOf: files.map {
            DocumentOpen(url: $0.url, sequence: seq, isPortableDraft: $0.isDraft)
        })
        drainDocumentOpens()
    }

    func handlePressureOutput(target balloonID: BalloonID, output: PressureOutput) {
        let now = ProcessInfo.processInfo.systemUptime
        guard output.armed else {
            layers.renderer?.pressureVisualHeightRequests.removeValue(forKey: balloonID)
            _ = enqueue([.clearPressureDepth(id: balloonID)])
            return
        }
        switch output.appliedMode {
        case .amplify:
            layers.renderer?.pressureVisualHeightRequests.removeValue(forKey: balloonID)
            let mult = output.grabMultiplier.isFinite ? min(max(output.grabMultiplier, 1.0), 4.0) : 1.0
            _ = enqueue([
                .clearPressureDepth(id: balloonID),
                .setGrabForceMultiplier(id: balloonID, multiplier: mult),
            ])
        case .depthPress:
            let worldPt = displays.toWorld(NSEvent.mouseLocation)
            let depthNorm = min(max(output.depth, -1.0), 1.0)
            let baseForce = settingsStore.settings.surfaceForceNewtons
            let forceN = baseForce * abs(depthNorm) * max(0.25, output.grabMultiplier)
            if abs(depthNorm) > 1e-3 && forceN > 1e-3 {
                let signedDepth = Float(depthNorm * 0.024)
                if let req = PressureVisualHeightRequest(
                    center: SIMD2<Float>(Float(worldPt.x), Float(worldPt.y)),
                    radius: 0.055,
                    signedDepth: signedDepth,
                    sampledAt: now,
                    maximumAge: 0.25,
                    acceptedHeldState: true
                ) {
                    layers.renderer?.pressureVisualHeightRequests[balloonID] = req
                }
                _ = enqueue([
                    .setGrabForceMultiplier(id: balloonID, multiplier: 1.0),
                    .setPressureDepth(id: balloonID, worldPoint: worldPt, normalizedDepth: depthNorm, forceNewtons: forceN),
                ])
            } else {
                layers.renderer?.pressureVisualHeightRequests.removeValue(forKey: balloonID)
                _ = enqueue([.clearPressureDepth(id: balloonID)])
            }
        }
    }

    @MainActor
    func restoredPressureConfigurationFromSettings() -> PressureConfiguration? {
        let persisted = settingsStore.settings.pressureCalibration
        guard persisted.ranges[1] != nil else { return nil }
        let config = PressureConfiguration(
            enabled: persisted.enabled,
            mode: settingsStore.settings.pressureModePreference,
            ranges: persisted.ranges,
            multiplier: persisted.multiplier
        )
        guard (try? config.validate()) != nil else { return nil }
        return config
    }

    @MainActor
    func restorePersistedPressureCalibrationIfNeeded() {
        guard layers.futurePressureHost == nil,
              layers.router != nil,
              layers.nativeDesktopVisible,
              let config = restoredPressureConfigurationFromSettings() else { return }
        do {
            let host = try layers.prepareFuturePressureHostForSettings()
            let calibration = try host.installCalibration(behavior: .generic, stage: 1)
            try host.configure(config, for: calibration)
        } catch {
            layers.invalidateFuturePressure()
            NSLog("Pressure calibration restore failed: %@", String(describing: error))
        }
    }

    @MainActor
    func prepareFuturePressureCalibration() {
        guard let model = menus.settingsWindow?.model else { return }
        if model.pressureCalibrationController?.isSessionActive == true,
           let host = layers.futurePressureHost,
           layers.futurePressureCancellation.isCurrent(host.cancellationEpoch) {
            return
        }
        model.pressureCalibrationController?.invalidate(preservePersisted: true)
        model.pressureCalibrationController = nil
        do {
            let host = try layers.prepareFuturePressureHostForSettings()
            let calibration = try host.installCalibration(behavior: .generic, stage: 1)
            let restored = restoredPressureConfigurationFromSettings()
            let controller = try PressureCalibrationViewController(
                profile: host.calibrationProfile(for: calibration),
                consumerAvailable: true,
                supportedModes: [.depthPress, .amplify],
                preferredMode: settingsStore.settings.pressureModePreference,
                initialConfiguration: restored,
                saveModePreference: { [weak self] mode in
                    self?.settingsStore.update { $0.pressureModePreference = mode }
                },
                saveConfiguration: { [weak self] cfg in
                    self?.settingsStore.update { s in
                        s.pressureModePreference = cfg.mode
                        s.pressureCalibration = PersistedPressureCalibration(
                            enabled: cfg.enabled,
                            ranges: cfg.ranges,
                            multiplier: cfg.multiplier
                        )
                    }
                },
                apply: { try host.configure($0, for: calibration) },
                revoke: { [weak self] in
                    try? host.invalidateCalibration(calibration)
                    self?.layers.invalidateFuturePressure()
                }
            )
            model.pressureCalibrationController = controller
            model.pressureCalibrationMessageKey = "触控板压力已绑定当前气球画布。"
        } catch {
            layers.invalidateFuturePressure()
            model.pressureCalibrationMessageKey = error.localizedDescription
        }
    }

    func drainDocumentOpens() {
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
                        let archive = try JSONDecoder().decode(WorldSessionArchive.self, from: data)
                        let cmds = BalloonPersistenceCoordinator.restoreCommands(from: archive)
                        // A Finder launch may arrive before the first window sample.
                        // That sample must spawn only the explicitly opened world.
                        if self.startupBalloonsPending {
                            self.pendingStartupCommands = cmds
                        } else {
                            self.awaitingSpawnedBalloons = cmds.contains(where: PowerGovernor.isSpawnCommand)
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
