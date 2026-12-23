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
}
