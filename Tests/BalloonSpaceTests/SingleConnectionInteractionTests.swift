import XCTest
import AppKit
import BalloonCore
import BalloonWorld2
@testable import BalloonSpace

final class SingleConnectionInteractionTests: XCTestCase {
    private func balloon(id: Int = 7, layer: BalloonLayer = .normal, center: SIMD2<Float> = SIMD2(0.2, 0.2)) -> BalloonSnapshot {
        let corners = [center + SIMD2(-0.01, -0.01), center + SIMD2(0.01, -0.01), center + SIMD2(0.01, 0.01), center + SIMD2(-0.01, 0.01)]
        return .init(id: id, shape: .round, color: .ice, layer: layer, vertices: corners, loopSizes: [4],
                     lambdaPerVertex: [1, 1, 1, 1], regionShape: [0],
                     nozzle: .init(base: center, axis: SIMD2(0, -1), isTied: true, lipWidth: 0.01),
                     contactNormals: [], isSelected: false, isGrabbed: false, isPinned: false,
                     isAutoInflating: false, pressureDeltaPa: 0, totalMoles: 1, fillRatio: 1,
                     dominantSpecies: .air, centroid: center)
    }
    private func rope(id: Int? = 0, source: Int = 7) -> ConnectionSnapshot {
        .init(kind: .rubberBandWindow, balloonA: source, balloonB: nil, windowID: 31,
              endpointA: SIMD2(0.2, 0.2), endpointB: SIMD2(0.8, 0.2), isActive: true,
              points: [SIMD2(0.5, 0.5)], id: id)
    }
    private func snapshot(balloons: [BalloonSnapshot]? = nil, ropes: [ConnectionSnapshot]? = nil) -> WorldSnapshot {
        .init(tick: 0, simTime: 0, balloons: balloons ?? [balloon()], connections: ropes ?? [rope()],
              sharedNozzleNodes: [], isPaused: false, effectiveTimeScale: 1, stepDuration: 0)
    }
    private var surfaces: [SurfaceProbe] {
        BalloonLayer.allCases.map { .init(displayID: 1, layer: $0, screenFrame: .init(x: 0, y: 0, width: 1000, height: 1000), ignoresMouseEvents: true) }
    }
    private func hit(_ snapshot: WorldSnapshot, point: NSPoint = .init(x: 500, y: 500), scale: Double = 0.001,
                     windows: [WindowObstacle] = [], dockRegions: [NSRect] = []) -> ConnectionSnapshot? {
        LayerManager.visibleConnectionHit(snapshot: snapshot, surfaces: surfaces, screenPoint: point,
                                           worldPoint: .init(x: Double(point.x) * scale, y: Double(point.y) * scale),
                                           pointsToMeters: scale, windows: windows, dockRegions: dockRegions)
    }
    private func click(_ item: NSMenuItem) throws {
        let action = try XCTUnwrap(item.action)
        let target = try XCTUnwrap(item.target as? NSObject)
        target.perform(action, with: item)
    }

    func testVisiblePolylineHitUsesDrawOrderAndScreenPointTolerance() {
        let snap = snapshot(ropes: [rope(id: 12), rope(id: 3)])
        XCTAssertEqual(hit(snap)?.id, 3, "last drawn on the same layer wins, not the largest ID")
        XCTAssertNil(hit(snap, point: .init(x: 500, y: 200)), "the straight chord is not drawn")
        XCTAssertNotNil(hit(snap, point: .init(x: 503, y: 500)))
        XCTAssertNil(hit(snap, point: .init(x: 510, y: 500)))
        XCTAssertNotNil(hit(snap, point: .init(x: 253, y: 250), scale: 0.002))
        XCTAssertNil(hit(snap, point: .init(x: 260, y: 250), scale: 0.002))
    }

    func testOldIDLessInactiveAndFullyTransparentConnectionsAreNotInteractive() {
        XCTAssertNil(hit(snapshot(ropes: [rope(id: nil)])))
        var inactive = rope(); inactive.isActive = false
        XCTAssertNil(hit(snapshot(ropes: [inactive])))
        var transparent = balloon(); transparent.color.alpha = 0
        XCTAssertNil(hit(snapshot(balloons: [transparent])))
    }

    func testBalloonPriorityAndBehindWindowOcclusionLeaveNativeClicksAvailable() {
        let covering = WindowObstacle(id: 90, frame: .init(x: 0.4, y: 0.4, width: 0.2, height: 0.2))
        XCTAssertNil(hit(snapshot(balloons: [balloon(layer: .behind)]), windows: [covering]))
        XCTAssertNotNil(hit(snapshot(balloons: [balloon(layer: .front)]), windows: [covering]))
        XCTAssertNil(hit(snapshot(balloons: [balloon(), balloon(id: 9, layer: .front, center: SIMD2(0.5, 0.5))])))
        XCTAssertNotNil(hit(snapshot(balloons: [balloon(layer: .front), balloon(id: 9, layer: .behind, center: SIMD2(0.5, 0.5))]), windows: [covering]))
    }

    func testRopeIsClippedToSourceDisplayAndCannotCaptureDockOrTriggerEdge() {
        var long = rope(); long.points = []; long.endpointB = SIMD2(1.8, 0.2)
        let twoScreens = surfaces + BalloonLayer.allCases.map {
            SurfaceProbe(displayID: 2, layer: $0, screenFrame: .init(x: 1000, y: 0, width: 1000, height: 1000), ignoresMouseEvents: true)
        }
        XCTAssertNil(LayerManager.visibleConnectionHit(snapshot: snapshot(ropes: [long]), surfaces: twoScreens,
                                                       screenPoint: .init(x: 1200, y: 200), worldPoint: .init(x: 1.2, y: 0.2),
                                                       pointsToMeters: 0.001, windows: []))
        XCTAssertNil(hit(snapshot(), dockRegions: [.init(x: 490, y: 490, width: 20, height: 20)]))
        var edge = rope(); edge.points = [SIMD2(0.5, 0)]
        XCTAssertNil(hit(snapshot(ropes: [edge]), point: .init(x: 500, y: 0)))
    }

    func testRightRopeGestureCapturesPressObjectAndScopeWithoutWorldGrabOrSelection() {
        let router = InputRouter()
        let scope = NSObject()
        var snap = snapshot()
        var currentScope: AnyObject? = scope
        var sent: [WorldCommand] = []
        var opened: [ConnectionSnapshot] = []
        var openedScopes: [AnyObject?] = []
        router.snapshot = { snap }
        router.toWorld = { .init(x: Double($0.x) * 0.001, y: Double($0.y) * 0.001) }
        router.pointsToMeters = 0.001
        router.visibleConnectionAt = { [self] in hit(snap, point: $0) }
        router.connectionScope = { currentScope }
        router.send = { sent += $0 }
        router.openConnectionMenu = { connection, scope, _, done in
            opened.append(connection); openedScopes.append(scope); done()
        }
        let point = NSPoint(x: 500, y: 500)
        XCTAssertTrue(router.shouldCapture(at: point))
        router.mouseDown(at: point, modifiers: [], rightButton: true)
        XCTAssertTrue(router.capturesRegardlessOfHit)
        snap.connections = [rope(id: 1)]
        currentScope = NSObject()
        router.mouseUp(at: point, modifiers: [])
        XCTAssertEqual(opened.map(\.id), [0])
        XCTAssertTrue(openedScopes[0] === scope)
        XCTAssertTrue(sent.isEmpty)
        XCTAssertFalse(router.isActive)
        router.allowsNewPress = { _ in false }
        router.mouseDown(at: point, modifiers: [], rightButton: true)
        router.mouseUp(at: point, modifiers: [])
        XCTAssertEqual(opened.count, 1, "Dock/new-press protection also holds if an overlay event was already queued")
    }

    func testBalloonRightClickWinsAndRopeRightDragStillUsesMarquee() {
        let router = InputRouter()
        var snap = snapshot(balloons: [balloon(center: SIMD2(0.5, 0.5))])
        var balloonsOpened: [Int?] = []
        var ropesOpened = 0
        var rectangles: [BoardRect?] = []
        router.snapshot = { snap }
        router.toWorld = { .init(x: Double($0.x) * 0.001, y: Double($0.y) * 0.001) }
        router.visibleConnectionAt = { _ in self.rope() }
        router.openContextMenu = { id, _, _, done in balloonsOpened.append(id); done() }
        router.openConnectionMenu = { _, _, _, done in ropesOpened += 1; done() }
        router.onMarquee = { rectangles.append($0) }
        let point = NSPoint(x: 500, y: 500)
        router.mouseDown(at: point, modifiers: [], rightButton: true)
        router.mouseUp(at: point, modifiers: [])
        XCTAssertEqual(balloonsOpened, [7]); XCTAssertEqual(ropesOpened, 0)
        snap = snapshot()
        router.mouseDown(at: point, modifiers: [], rightButton: true)
        router.mouseDragged(to: .init(x: 550, y: 550), modifiers: [])
        XCTAssertNotNil(router.activeMarquee)
        router.mouseUp(at: .init(x: 550, y: 550), modifiers: [])
        XCTAssertEqual(ropesOpened, 0); XCTAssertNil(router.activeMarquee)
        XCTAssertTrue(rectangles.contains { $0 != nil })
    }

    func testConnectionMenuDeletesCapturedIDAndRejectsMissingOrRebuiltScope() throws {
        Localization.current = .zh
        let controller = ContextMenuController()
        let originalScope = NSObject()
        var scope: AnyObject? = originalScope
        var snap = snapshot(ropes: [rope(id: 0), rope(id: 1)])
        var commands: [WorldCommand] = []
        controller.snapshot = { snap }
        controller.connectionScope = { scope }
        controller.send = { commands += $0 }
        let old = controller.buildConnection(for: snap.connections[0], scope: originalScope)
        let other = controller.buildConnection(for: snap.connections[1], scope: originalScope)
        old.update(); other.update()
        XCTAssertEqual(old.items.map(\.title), ["断开连接"])
        XCTAssertTrue(old.items[0].isEnabled)
        try click(old.items[0]); XCTAssertEqual(commands, [.disconnectConnection(id: 0)])
        scope = NSObject()
        try click(other.items[0]); XCTAssertEqual(commands.count, 1)
        let rebuilt = controller.buildConnection(for: snap.connections[0], scope: scope)
        snap.connections.removeFirst()
        try click(rebuilt.items[0]); XCTAssertEqual(commands.count, 1)
        let missingID = controller.buildConnection(for: rope(id: nil), scope: scope)
        missingID.update(); XCTAssertFalse(missingID.items[0].isEnabled)
    }

    func testActualBackendArchiveRestoreScopeAndMenuCommandDeleteExactlyOneCurrentRope() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let asset = try BalloonMeshAsset.load(Data(contentsOf: root.appendingPathComponent("Resources/meshes/round.balloonmesh")))
        var settings = PhysicsSettings(); settings.gravity = 0
        let tuning = World2BackendCandidate.defaultConnectionTuning
        let windows = [WindowObstacle(id: 31, frame: .init(x: 2, y: 0, width: 1, height: 1))]
        let obstacles = ObstacleSnapshot(windows: windows)
        let scene = try World2FixedScene(bodies: [.init(id: 7, asset: asset, layer: .front)], settings: settings,
                                         obstacles: obstacles, connectionTuning: tuning)
        _ = try scene.step(realElapsed: 0, commands: [
            .connectToWindowEdge(id: 7, windowID: 31, anchor: .init(edge: .left, t: 0.25)),
            .connectToWindowEdge(id: 7, windowID: 31, anchor: .init(edge: .top, t: 0.75))])
        let archive = try WorldPersistence.saved(from: scene)
        let restored = try WorldPersistence.restoredWorld2Scene(from: archive, assets: [asset], settings: settings,
                                                               obstacles: obstacles, connectionTuning: tuning)
        var snapshot = try restored.renderWorldSnapshot()
        XCTAssertEqual(snapshot.connections.count, 2)
        XCTAssertEqual(Set(snapshot.connections.compactMap(\.id)).count, 2)
        let controller = ContextMenuController()
        controller.snapshot = { snapshot }
        controller.connectionScope = { restored }
        let stale = controller.buildConnection(for: try scene.renderSnapshotConnections().connections[0], scope: scene)
        XCTAssertFalse(stale.items[0].isEnabled, "restored IDs belong to the restored scene, not the archived scene")
        var sent: [WorldCommand] = []
        controller.send = { sent += $0 }
        let target = snapshot.connections[1]
        XCTAssertFalse(target.points.isEmpty)
        let point = target.points[target.points.count / 2]
        let actualSurfaces = BalloonLayer.allCases.map {
            SurfaceProbe(displayID: 1, layer: $0, screenFrame: .init(x: -1000, y: -1000, width: 5000, height: 5000), ignoresMouseEvents: true)
        }
        let hit = try XCTUnwrap(LayerManager.visibleConnectionHit(snapshot: snapshot, surfaces: actualSurfaces,
                                                                  screenPoint: .init(x: Double(point.x) * 1000, y: Double(point.y) * 1000),
                                                                  worldPoint: .init(x: Double(point.x), y: Double(point.y)),
                                                                  pointsToMeters: 0.001, windows: windows))
        XCTAssertEqual(hit.id, target.id)
        let menu = controller.buildConnection(for: hit, scope: restored)
        try click(menu.items[0])
        _ = try restored.step(realElapsed: 0, commands: sent)
        snapshot = try restored.renderWorldSnapshot()
        XCTAssertEqual(snapshot.connections.count, 1)
        XCTAssertNotEqual(snapshot.connections[0].id, target.id)
        let afterArchive = try WorldPersistence.saved(from: restored)
        XCTAssertEqual(afterArchive.connections.count, 1)
        XCTAssertEqual(afterArchive.connections[0].windowEdge, archive.connections[0].windowEdge)
        let candidate = World2BackendCandidate(assets: [asset], settings: settings, connectionTuning: tuning)
        XCTAssertNotNil(candidate.connectionScope)
    }

    func testScopedMenuCommandCannotDeleteReusedIDAfterClickAndBeforeExecution() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let asset = try BalloonMeshAsset.load(Data(contentsOf: root.appendingPathComponent("Resources/meshes/round.balloonmesh")))
        var settings = PhysicsSettings(); settings.gravity = 0
        let tuning = World2BackendCandidate.defaultConnectionTuning
        let obstacles = ObstacleSnapshot(windows: [WindowObstacle(id: 31, frame: .init(x: 2, y: 0, width: 1, height: 1))])
        let original = try World2FixedScene(bodies: [.init(id: 7, asset: asset, layer: .front)], settings: settings,
                                            obstacles: obstacles, connectionTuning: tuning)
        _ = try original.step(realElapsed: 0, commands: [
            .connectToWindowEdge(id: 7, windowID: 31, anchor: .init(edge: .left, t: 0.25)),
            .connectToWindowEdge(id: 7, windowID: 31, anchor: .init(edge: .top, t: 0.75))])
        let archive = try WorldPersistence.saved(from: original)
        var actual = original
        var published = ConnectionInteractionState(snapshot: try original.renderWorldSnapshot(), scope: original)
        let connection = try XCTUnwrap(published.snapshot?.connections.first)
        let router = InputRouter(), controller = ContextMenuController()
        var menu: NSMenu?
        var queue = ScopedConnectionCommandQueue()
        var unscoped: [WorldCommand] = []
        router.toWorld = { .init(x: Double($0.x), y: Double($0.y)) }
        router.visibleScopedConnectionAt = { _ in
            published.scope.map { .init(connection: connection, scope: $0) }
        }
        router.openConnectionMenu = { connection, scope, _, done in
            menu = controller.buildConnection(for: connection, scope: scope); done()
        }
        controller.connectionState = { published }
        // Deliberately inconsistent legacy readers must not be consulted when the atomic reader exists.
        controller.snapshot = { nil }; controller.connectionScope = { nil }
        controller.send = { unscoped += $0 }
        controller.sendScopedConnectionCommand = { command, scope in queue.enqueue(command, scope: scope) }
        let point = NSPoint(x: 100, y: 100)
        router.mouseDown(at: point, modifiers: [], rightButton: true)
        router.mouseUp(at: point, modifiers: [])
        try click(try XCTUnwrap(menu?.items.first))
        XCTAssertTrue(unscoped.isEmpty)
        let batch = queue.drain()
        XCTAssertEqual(ScopedConnectionCommandQueue.commands(in: batch, matching: original), [.disconnectConnection(id: try XCTUnwrap(connection.id))])
        // Model a rebuild after the click and after the queue was drained, before candidate.step.
        actual = try WorldPersistence.restoredWorld2Scene(from: archive, assets: [asset], settings: settings,
                                                        obstacles: obstacles, connectionTuning: tuning)
        XCTAssertFalse(actual === original)
        let restoredBefore = try actual.renderWorldSnapshot()
        XCTAssertEqual(restoredBefore.connections.map(\.id), published.snapshot?.connections.map(\.id), "actual archive restoration reuses per-scene IDs")
        let filtered = ScopedConnectionCommandQueue.commands(in: batch, matching: actual)
        XCTAssertTrue(filtered.isEmpty)
        _ = try actual.step(realElapsed: 0, commands: filtered)
        XCTAssertEqual(try actual.renderWorldSnapshot().connections.map(\.id), restoredBefore.connections.map(\.id))
        // Keeping the old snapshot for display while withholding its scope disables its old menu.
        published.scope = nil
        try click(try XCTUnwrap(menu?.items.first))
        XCTAssertTrue(queue.drain().isEmpty)
        published = .init(snapshot: try actual.renderWorldSnapshot(), scope: actual)
        // A rebuild between press and release also keeps the press owner and cannot queue a command.
        router.mouseDown(at: point, modifiers: [], rightButton: true)
        published = .init(snapshot: restoredBefore, scope: original)
        router.mouseUp(at: point, modifiers: [])
        try click(try XCTUnwrap(menu?.items.first))
        XCTAssertTrue(queue.drain().isEmpty)
        // New menu on the accepted current scene executes exactly one real connection deletion.
        published = .init(snapshot: restoredBefore, scope: actual)
        let current = controller.buildConnection(for: try XCTUnwrap(restoredBefore.connections.first), scope: actual)
        try click(current.items[0])
        _ = try actual.step(realElapsed: 0, commands: ScopedConnectionCommandQueue.commands(in: queue.drain(), matching: actual))
        XCTAssertEqual(try actual.renderWorldSnapshot().connections.count, 1)
    }
}
