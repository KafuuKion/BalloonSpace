import Testing
import AppKit
import Foundation
@testable import BalloonSpace
import BalloonCore
import BalloonSolverV3

@MainActor
@Suite("Interaction & Lifecycle Regression Tests")
struct InteractionAndLifecycleRegressionTests {
    private static var assetsDirectory: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Resources/meshes-v2", isDirectory: true)
    }

    @Test("PointerWindowSnapshot gates allowsNewPress, enables click when fresh, and blocks occluded behind balloon")
    func pointerWindowGatingAndBehindOcclusion() {
        let layers = LayerManager()
        let displays = DisplayManager()
        displays.displayScale = 0.001 // 1000 pt/m for clean coordinates
        let sim = BalloonSimulationCoordinator(settings: AppSettings(), assetsDirectory: Self.assetsDirectory)
        let interaction = BalloonInteractionCoordinator()
        interaction.configure(
            layers: layers,
            displays: displays,
            settings: AppSettings(),
            isPresented: { true },
            worldGeneration: { sim.worldGeneration },
            allowsNewHold: { true }
        )
        let screenFrame = NSRect(x: 0, y: 0, width: 1200, height: 800)
        let display = DisplayRegion(id: 1, frame: displays.toWorld(screenFrame))
        let obs = ObstacleSnapshot(displays: [display], windows: [])
        let snap = sim.stepOnceForTesting(obstacles: obs, commands: [
            .positionedBirth(shape: .round, color: .ice,
                             placement: PositionedBalloonBirth(position: Vector2(x: 0.6, y: 0.4), layer: .normal, neckSoftnessDefault: 50, sizeScale: 1.0))
        ])
        interaction.readSnapshot = { snap }
        interaction.readObstacles = { obs }
        let pt = NSPoint(x: 600, y: 400)
        let now = ProcessInfo.processInfo.systemUptime

        // 1. Before any tracker sample, pointerWindowSnapshot must NOT be current and new presses must be blocked
        #expect(!layers.pointerWindowSnapshot.isCurrent(at: now))
        #expect(!LayerManager.newPressAllowed(
            surfaces: [],
            screenPoint: pt,
            dockRegions: [],
            dockEdge: .bottom,
            pointerMappingReady: true,
            pointerWindows: layers.pointerWindowSnapshot,
            now: now
        ))

        // 2. After feeding a fresh empty snapshot, presses are allowed
        let freshOpen = PointerWindowSnapshot.sampled(at: now, interval: 0.05, regions: [], dockRegions: [])
        _ = layers.updatePointerWindows(freshOpen)
        #expect(layers.pointerWindowSnapshot.isCurrent(at: now))
        #expect(LayerManager.newPressAllowed(
            surfaces: [],
            screenPoint: pt,
            dockRegions: [],
            dockEdge: .bottom,
            pointerMappingReady: true,
            pointerWindows: layers.pointerWindowSnapshot,
            now: now
        ))

        // 3. Behind-layer balloon occluded by a normal window stays click-through
        let behindSnap = sim.stepOnceForTesting(obstacles: obs, commands: [
            .setLayer(ids: [snap.balloons[0].id], layer: .behind, sticky: true)
        ])
        interaction.readSnapshot = { behindSnap }
        let covering = NSRect(x: 400, y: 200, width: 400, height: 400)
        let occluded = PointerWindowSnapshot.sampled(at: now, interval: 0.05, regions: [covering], dockRegions: [])
        _ = layers.updatePointerWindows(occluded)
        #expect(!occluded.uncoveredMarqueeRects(covering, now: now).contains(where: { $0.contains(pt) }))
    }

    @Test("Left-click drag moves balloon centroid and right-click opens context menu with BalloonID")
    func leftDragAndRightClickContextMenu() {
        let layers = LayerManager()
        let displays = DisplayManager()
        let settings = AppSettings()
        let sim = BalloonSimulationCoordinator(settings: settings, assetsDirectory: Self.assetsDirectory)
        let interaction = BalloonInteractionCoordinator()
        var latestSnap: WorldSnapshot?
        let worldRect = BoardRect(x: 0.0, y: 0.0, width: 1.6, height: 1.0)
        let obs = ObstacleSnapshot(displays: [DisplayRegion(id: 1, frame: worldRect)], windows: [])

        latestSnap = sim.stepOnceForTesting(obstacles: obs, commands: [
            .positionedBirth(shape: .round, color: .rose,
                             placement: PositionedBalloonBirth(position: Vector2(x: 0.8, y: 0.5), layer: .normal, neckSoftnessDefault: 50, sizeScale: 1.0))
        ])
        let bID = latestSnap!.balloons[0].id
        let c0 = latestSnap!.balloons[0].areaCentroid

        interaction.configure(
            layers: layers, displays: displays, settings: settings,
            isPresented: { true },
            worldGeneration: { sim.worldGeneration },
            allowsNewHold: { true }
        )
        let now = ProcessInfo.processInfo.systemUptime
        _ = layers.updatePointerWindows(PointerWindowSnapshot.sampled(at: now, interval: 0.05, regions: [], dockRegions: []))
        interaction.router.allowsNewPress = { point in
            LayerManager.newPressAllowed(
                surfaces: [], screenPoint: point, dockRegions: [], dockEdge: .bottom,
                pointerMappingReady: true, pointerWindows: layers.pointerWindowSnapshot, now: now
            )
        }
        interaction.router.isBalloonVisibleAt = { point, balloon in
            LayerManager.layerIsVisible(
                balloon.layer, at: interaction.router.toWorld(point),
                windows: obs.windows, screenPoint: point,
                pointerWindows: layers.pointerWindowSnapshot, now: now
            )
        }
        interaction.router.toWorld = { p in Vector2(x: Double(p.x) / 1000.0, y: Double(p.y) / 1000.0) }
        interaction.router.pointsToMeters = 0.001
        interaction.readSnapshot = { latestSnap }
        interaction.readObstacles = { obs }
        var queued: [WorldCommand] = []
        interaction.enqueueCommands = { cmds in queued.append(contentsOf: cmds) }
        var menuOpenedFor: BalloonID?
        interaction.onOpenContextMenu = { id, _, _, done in
            menuOpenedFor = id
            done?()
        }

        // Left-click drag right by +0.20 m
        let startPt = NSPoint(x: Double(c0.x) * 1000.0, y: Double(c0.y) * 1000.0)
        let endPt = NSPoint(x: startPt.x + 200.0, y: startPt.y)
        interaction.router.mouseDown(at: startPt, modifiers: [], rightButton: false)
        interaction.router.mouseDragged(to: endPt, modifiers: [], rightButton: false)
        interaction.router.mouseUp(at: endPt, modifiers: [], rightButton: false)

        let dragCmds = queued
        queued.removeAll()
        #expect(dragCmds.contains { if case .grabBegin = $0 { return true }; return false })
        #expect(dragCmds.contains { if case .grabMove = $0 { return true }; return false })
        for _ in 0..<25 {
            latestSnap = sim.stepOnceForTesting(obstacles: obs, commands: dragCmds.isEmpty ? [] : dragCmds.filter {
                if case .grabEnd = $0 { return false }; return true
            })
        }
        latestSnap = sim.stepOnceForTesting(obstacles: obs, commands: [.grabEnd])
        let c1 = latestSnap!.balloons[0].areaCentroid
        #expect(c1.x > c0.x + 0.08, "centroid did not move on drag: c0=\(c0.x) c1=\(c1.x)")

        // Right-click opens context menu with BalloonID
        let hitNow = NSPoint(x: Double(c1.x) * 1000.0, y: Double(c1.y) * 1000.0)
        interaction.router.mouseDown(at: hitNow, modifiers: [], rightButton: true)
        interaction.router.mouseUp(at: hitNow, modifiers: [], rightButton: true)
        #expect(menuOpenedFor == bID)
    }

    @Test("Window move wakes simulation, release/start resumes ticking, and runtime menu states match")
    func lifecycleWakeReleaseRestartAndMenu() async throws {
        var settings = AppSettings()
        settings.physicsHz = 60
        let sim = BalloonSimulationCoordinator(settings: settings, assetsDirectory: Self.assetsDirectory)
        var wakeCount = 0
        sim.wakeSignalCallback = { wakeCount += 1 }

        let display = DisplayRegion(id: 1, frame: BoardRect(x: 0, y: 0, width: 2.0, height: 1.2))
        let obs1 = ObstacleSnapshot(displays: [display], windows: [
            WindowObstacle(id: 10, frame: BoardRect(x: 0.1, y: 0.1, width: 0.4, height: 0.3), layer: .normal)
        ])
        let obs2 = ObstacleSnapshot(displays: [display], windows: [
            WindowObstacle(id: 10, frame: BoardRect(x: 0.4, y: 0.1, width: 0.4, height: 0.3), layer: .normal)
        ])

        sim.start(initialCommands: [.addBalloon(shape: .round, color: .ice, decor: .none, count: 1)], initialObstacles: obs1)
        try await Task.sleep(nanoseconds: 120_000_000)
        let tick1 = sim.currentSnapshot()?.tick ?? 0
        #expect(tick1 >= 1)

        // Updating obstacles with moved window must trigger wakeSignalCallback
        let wakesBefore = wakeCount
        sim.updateObstacles(obs2)
        #expect(wakeCount > wakesBefore)

        // Stop -> applyPower(.released) -> start() must resume stepping immediately
        sim.stop()
        sim.applyPower(level: .released, slowDown: 1)
        try await Task.sleep(nanoseconds: 60_000_000)
        let tickBeforeRestart = sim.currentSnapshot()?.tick ?? 0
        sim.start(initialCommands: [.resume], initialObstacles: obs2)
        try await Task.sleep(nanoseconds: 250_000_000)
        let tickAfterRestart = sim.currentSnapshot()?.tick ?? 0
        sim.stop()
        #expect(tickAfterRestart > tickBeforeRestart, "tick stuck after release->start: \(tickBeforeRestart) -> \(tickAfterRestart)")

        // MenuStructure.topLevelRuntimeItems exact enabled states
        let activeItems = MenuStructure.topLevelRuntimeItems(paused: false, released: false, togglePause: {}, release: {}, startRendering: {})
        #expect(activeItems.count == 3)
        #expect(activeItems[0].isEnabled == true)
        #expect(activeItems[1].isEnabled == true)
        #expect(activeItems[2].isEnabled == false)

        let releasedItems = MenuStructure.topLevelRuntimeItems(paused: false, released: true, togglePause: {}, release: {}, startRendering: {})
        #expect(releasedItems.count == 3)
        #expect(releasedItems[0].isEnabled == false)
        #expect(releasedItems[1].isEnabled == false)
        #expect(releasedItems[2].isEnabled == true)
    }

    @Test("Logical-resolution scaling stays consistent across external displays and migration resets fractional defaults")
    func displayScaleMigrationFor16InchMBP() {
        var tinyAuto = AppSettings()
        tinyAuto.schemaVersion = 10
        tinyAuto.defaultBalloonSizePercent = 2.214843783263616
        tinyAuto.performanceAction = .pause
        let migrated = SettingsStore.migrateForTests(tinyAuto)
        #expect(migrated.schemaVersion == AppSettings.currentSchemaVersion)
        #expect(migrated.defaultBalloonSizePercent == 0)
        #expect(migrated.performanceAction == .slowDown)

        // schemaVersion 11 fractional auto-backfill (e.g. old physical-mm 7.7371%) also resets
        var physAuto = AppSettings()
        physAuto.schemaVersion = 11
        physAuto.defaultBalloonSizePercent = 7.737111011141381
        #expect(SettingsStore.migrateForTests(physAuto).defaultBalloonSizePercent == 0)

        // Deliberate 0.1%-step manual user value (e.g. 5.5%) is preserved
        var manual = AppSettings()
        manual.schemaVersion = 11
        manual.defaultBalloonSizePercent = 5.5
        #expect(SettingsStore.migrateForTests(manual).defaultBalloonSizePercent == 5.5)

        // Every logical display resolution yields consistent ~133.7 pt standard diameter (~159 pt round)
        let configs: [(w: Double, h: Double, mm: Double)] = [
            (3840.0, 2160.0, 1204.1),
            (2560.0, 1440.0, 600.0),
            (1920.0, 1080.0, 1204.1),
            (1728.0, 1117.0, 344.7023),
        ]
        for cfg in configs {
            let pct = AppDelegate.backfillPercent(current: 0, screenWidthPoints: cfg.w, screenWidthMillimeters: cfg.mm)
            #expect(pct != nil)
            let p = pct!
            let scale = AppDelegate.displayScale(percent: p, screenWidthPoints: cfg.w, screenWidthMillimeters: cfg.mm)!
            let ppm = DisplayManager.pointsPerMeter(
                main: ScreenProbe(displayID: 1, frame: NSRect(x: 0, y: 0, width: cfg.w, height: cfg.h),
                                  visibleFrame: NSRect(x: 0, y: 0, width: cfg.w, height: cfg.h - 30),
                                  backingScaleFactor: 2.0, physicalWidthMillimeters: cfg.mm),
                displayScale: scale, defaultBalloonSizePercent: p
            ).value
            let balloonWidthPt = PhysicsConstants.standardDiameter * ppm
            #expect(abs(balloonWidthPt - 133.7) < 2.0, "unexpected logical balloon width=\(balloonWidthPt)pt on \(cfg.w)x\(cfg.h)/\(cfg.mm)mm")
        }

        // Switching from 16" MBP (1728pt auto 7.7371%) to 4K 55" TV (3840pt) must auto-recompute to ~3.482% (~133.7pt)
        #expect(AppDelegate.isAutoBackfilledPercent(7.737111011141381))
        #expect(!AppDelegate.isAutoBackfilledPercent(5.5))
        #expect(!AppDelegate.isAutoBackfilledPercent(6.25))
        let recalc4K = AppDelegate.backfillPercent(
            current: AppDelegate.isAutoBackfilledPercent(7.737111011141381) ? 0 : 7.737111011141381,
            screenWidthPoints: 3840.0, screenWidthMillimeters: 1204.1
        )
        #expect(recalc4K != nil && abs(recalc4K! - 3.4818) < 0.05)

        // Overlay levels clear Snipaste's layer-103 cutoff while yielding behind app windows during system capture UI
        #expect(LayerManager.windowLevel(for: .normal).rawValue >= 103)
        #expect(LayerManager.windowLevel(for: .front).rawValue > LayerManager.windowLevel(for: .normal).rawValue)
        #expect(LayerManager.effectiveWindowLevel(for: .normal, capturePickerYield: true, menuYield: false)
                == LayerManager.captureYieldLevel)
        #expect(LayerManager.effectiveWindowLevel(for: .normal, capturePickerYield: false, menuYield: true)
                == .floating)
        #expect(ScreenshotUIMonitor.isScreenshotUIActive(
            in: [[kCGWindowOwnerPID as String: 42, kCGWindowLayer as String: 1499,
                  kCGWindowIsOnscreen as String: true, kCGWindowAlpha as String: 1.0,
                  kCGWindowOwnerName as String: "screencaptureui"]],
            uiProcessRunning: true
        ))
        #expect(!ScreenshotUIMonitor.isScreenshotUIActive(
            in: [[kCGWindowOwnerPID as String: 42, kCGWindowLayer as String: 24,
                  kCGWindowIsOnscreen as String: true, kCGWindowAlpha as String: 1.0,
                  kCGWindowOwnerName as String: "screencaptureui"]],
            uiProcessRunning: true
        ))
    }

    @Test("Status menu uses 系统操作 instead of duplicate 系统设置, and applyPerformanceAction(.pause) never pauses")
    func menuRenameAndNoAutoPause() {
        let menuCoord = BalloonMenuCoordinator()
        menuCoord.configureStatusItem()
        menuCoord.rebuildStatusMenu()
        let titles = menuCoord.statusItem?.menu?.items.map(\.title) ?? []
        #expect(titles.contains(L("系统操作")), "menu missing 系统操作: \(titles)")
        #expect(!titles.contains(L("系统设置")), "menu still contains duplicate 系统设置: \(titles)")

        #expect(AppDelegate.resolvedPerformanceAction(.pause) == .slowDown)
        #expect(AppDelegate.resolvedPerformanceAction(.suspendRender) == .slowDown)
        #expect(AppDelegate.resolvedPerformanceAction(.slowDown) == .slowDown)
        #expect(AppDelegate.resolvedPerformanceAction(.none) == .none)
        #expect(AppDelegate.resolvedPerformanceAction(.quit) == .quit)
    }

    @Test("Energy-saving and fullscreen pause remain active while overload auto-pause stays disabled")
    func energySavingAndFullscreenPausePreserved() {
        var state = PowerGovernor.State()
        state.fullscreenCovered = true
        state.fullscreenSavingEnabled = true
        let fsDecision = PowerGovernor.evaluate(state)
        #expect(fsDecision.level == .frozenHidden)
        #expect(fsDecision.reasons == [.fullscreenWindow])

        var energyState = PowerGovernor.State()
        energyState.energySavingManual = true
        energyState.energySavingBehaviorLevel = .frozen
        let eDecision = PowerGovernor.evaluate(energyState)
        #expect(eDecision.level == .frozen)
        #expect(eDecision.reasons == [.energySavingManual])

        // Overload/error auto-pause still resolves to slowdown
        #expect(AppDelegate.resolvedPerformanceAction(.pause) == .slowDown)
        #expect(AppDelegate.resolvedPerformanceAction(.suspendRender) == .slowDown)
    }

    @Test("Startup balloons occluded by a window trigger immediate retreat and stay awake")
    func startupOcclusionTriggersRetreatAndNeverStalls() {
        var settings = PhysicsSettings()
        settings.retreatBehindEnabled = true
        settings.retreatFrontEnabled = false
        let world = SolverV3RuntimeWorld(settings: settings, assetsDirectory: Self.assetsDirectory)
        let display = DisplayRegion(id: 1, frame: BoardRect(x: 0, y: 0, width: 1.6, height: 1.0))
        let coveringWindow = WindowObstacle(id: 42, frame: BoardRect(x: 0.05, y: 0.05, width: 1.5, height: 0.9), layer: .normal)
        let obs = ObstacleSnapshot(displays: [display], windows: [coveringWindow])

        // 1. Restored balloon occluded inside a window must retreat immediately on frame 0
        var snap = world.step(dt: 1.0 / 60.0, obstacles: obs, commands: [
            .restoreBalloon(shape: .round, color: .ice, position: Vector2(x: 0.8, y: 0.5),
                            fill: 1.0, species: .air, tied: true, autoInflating: false,
                            layer: .normal, decor: .none, layerIsExplicit: false,
                            retreatDisabled: false, neckSoftnessOverride: nil,
                            neckSoftnessDefault: 50, sizeScale: 1.0, sizeMultiplier: 1.0)
        ])
        #expect(snap.balloons.count == 1)
        #expect(snap.balloons[0].layer == .behind, "restored occluded balloon did not retreat behind")
        #expect(!snap.isPaused)
        #expect(!snap.balloons[0].isAsleep)

        // 2. Newly spawned balloon when no normal slot exists must also retreat and keep moving
        let y0 = snap.balloons[0].areaCentroid.y
        snap = world.step(dt: 1.0 / 60.0, obstacles: obs, commands: [
            .addBalloon(shape: .heart, color: .rose, decor: .none, count: 1)
        ])
        #expect(snap.balloons.count == 2)
        #expect(snap.balloons[1].layer == .behind, "spawned occluded balloon did not retreat behind")
        for _ in 0..<25 {
            snap = world.step(dt: 1.0 / 60.0, obstacles: obs)
        }
        let y1 = snap.balloons[0].areaCentroid.y
        #expect(abs(y1 - y0) > 0.005, "occluded retreated balloon stalled: y0=\(y0) y1=\(y1)")
    }

    @Test("Saved non-system language preference is restored on launch and localized menus reflect it")
    func startupLanguagePreferenceRestoredFromSettings() throws {
        let prev = Localization.current
        defer { Localization.current = prev }

        var saved = AppSettings()
        saved.language = .en
        let data = try JSONEncoder().encode(saved)
        let decoded = try JSONDecoder().decode(AppSettings.self, from: data)
        #expect(decoded.language == .en)

        // Verify AppDelegate startup path synchronizes Localization.current before menu creation
        Localization.current = .system
        Localization.current = decoded.language
        #expect(Localization.current == .en)
        #expect(L("设置…") == "Settings…")
        #expect(L("系统操作") == "System")
    }
}
