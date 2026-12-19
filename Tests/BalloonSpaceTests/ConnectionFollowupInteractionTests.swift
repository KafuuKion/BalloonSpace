import XCTest
import AppKit
import BalloonCore
@testable import BalloonSpace

final class ConnectionFollowupInteractionTests: XCTestCase {
    private func rope(window: Bool = true) -> ConnectionSnapshot {
        .init(kind: window ? .rubberBandWindow : .rubberBandBalloon, balloonA: 7, balloonB: window ? nil : 9,
              windowID: window ? 31 : nil, endpointA: SIMD2(0, 0), endpointB: SIMD2(2, 0), isActive: true,
              points: [SIMD2(1, 1)], id: 0)
    }
    private func snapshot(_ rope: ConnectionSnapshot) -> WorldSnapshot {
        let b = BalloonSnapshot(id: 7, shape: .round, color: .ice, layer: .normal,
                                vertices: [SIMD2(-0.1, -0.1), SIMD2(0.1, -0.1), SIMD2(0, 0.1)],
                                loopSizes: [3], lambdaPerVertex: [1, 1, 1], regionShape: [0],
                                nozzle: .init(base: SIMD2(0, 0), axis: SIMD2(0, -1), isTied: true, lipWidth: 0.01),
                                contactNormals: [], isSelected: false, isGrabbed: false, isPinned: false,
                                isAutoInflating: false, pressureDeltaPa: 0, totalMoles: 1, fillRatio: 1,
                                dominantSpecies: .air, centroid: SIMD2(0, 0))
        var snapshot = WorldSnapshot(tick: 0, simTime: 0, balloons: [b], connections: [rope], sharedNozzleNodes: [],
                                     isPaused: false, effectiveTimeScale: 1, stepDuration: 0)
        snapshot.connectionWindowIDs = [31, 32]
        return snapshot
    }
    private func click(_ item: NSMenuItem) throws {
        let target = try XCTUnwrap(item.target as? NSObject), action = try XCTUnwrap(item.action)
        target.perform(action, with: item)
    }

    func testWindowEndpointUsesActualEndpointAndScreenScaledTolerance() {
        XCTAssertTrue(ConnectionInteractionRequest.isWindowEndpoint(rope(), point: .init(x: 2.004, y: 0), tolerance: 0.006))
        XCTAssertFalse(ConnectionInteractionRequest.isWindowEndpoint(rope(), point: .init(x: 1, y: 1), tolerance: 0.006))
        XCTAssertFalse(ConnectionInteractionRequest.isWindowEndpoint(rope(window: false), point: .init(x: 2, y: 0), tolerance: 0.006))
        XCTAssertFalse(ConnectionInteractionRequest.isWindowEndpoint(rope(), point: .init(x: 2, y: 0), tolerance: .nan))
    }

    func testDragCapturesDisplayedSegmentInsteadOfEndpointChord() throws {
        let scope = NSObject()
        let request = try XCTUnwrap(ConnectionInteractionRequest.drag(rope(), scope: scope, point: .init(x: 0.5, y: 0.5)))
        XCTAssertEqual(request.segmentIndex, 0)
        XCTAssertEqual(request.segmentFraction, 0.5, accuracy: 1e-12)
        XCTAssertTrue(request.scope === scope)
        var invalid = rope(); invalid.points = [SIMD2(.nan, 1)]
        XCTAssertNil(ConnectionInteractionRequest.drag(invalid, scope: scope, point: .zero))
        invalid = rope(); invalid.isActive = false
        XCTAssertNil(ConnectionInteractionRequest.drag(invalid, scope: scope, point: .zero))
        invalid = rope(); invalid.id = nil
        XCTAssertNil(ConnectionInteractionRequest.drag(invalid, scope: scope, point: .zero))
    }

    func testEndpointMenuRequiresBackendAndUsesLatestFrontmostCommittedTarget() throws {
        Localization.current = .zh
        let controller = ContextMenuController(), scope = NSObject(), connection = rope()
        var state = ConnectionInteractionState(snapshot: snapshot(connection), scope: scope)
        var windows = [WindowObstacle(id: 32, frame: .init(x: 3, y: 0, width: 1, height: 1))]
        controller.connectionState = { state }
        controller.windows = { windows }
        let disabled = controller.buildConnection(for: connection, scope: scope, worldPoint: .init(x: 2, y: 0), endpointTolerance: 0.006)
        disabled.update()
        XCTAssertEqual(disabled.items.map(\.title), ["断开连接", "重新连接到最上层窗口"])
        XCTAssertFalse(disabled.items[1].isEnabled)
        var requests: [ConnectionReconnectRequest] = []
        controller.reconnectConnection = { requests.append($0) }
        let menu = controller.buildConnection(for: connection, scope: scope, worldPoint: .init(x: 2, y: 0), endpointTolerance: 0.006)
        menu.update(); XCTAssertTrue(menu.items[1].isEnabled)
        windows.insert(.init(id: 31, frame: .init(x: 4, y: 0, width: 1, height: 1)), at: 0)
        try click(menu.items[1])
        XCTAssertEqual(requests.count, 1)
        XCTAssertEqual(requests[0].windowID, 31)
        XCTAssertEqual(requests[0].connection.id, 0)
        XCTAssertEqual(requests[0].anchor.edge, .left)
        XCTAssertTrue(requests[0].scope === scope)
        state.scope = NSObject()
        try click(menu.items[1]); XCTAssertEqual(requests.count, 1)
    }

    func testReconnectNoTargetAndMissingSourceDoNotSendOrDelete() throws {
        let controller = ContextMenuController(), scope = NSObject(), connection = rope()
        var state = ConnectionInteractionState(snapshot: snapshot(connection), scope: scope)
        controller.connectionState = { state }
        controller.reconnectConnection = { _ in XCTFail("invalid target must leave original rope intact") }
        controller.send = { _ in XCTFail("reconnect never emits separate disconnect and connect") }
        let missing = controller.buildConnection(for: connection, scope: scope, worldPoint: .init(x: 2, y: 0), endpointTolerance: 0.006)
        missing.update(); XCTAssertFalse(missing.items[1].isEnabled)
        controller.windows = { [.init(id: 99, frame: .init(x: 3, y: 0, width: 1, height: 1))] }
        let uncommitted = controller.buildConnection(for: connection, scope: scope, worldPoint: .init(x: 2, y: 0), endpointTolerance: 0.006)
        uncommitted.update(); XCTAssertFalse(uncommitted.items[1].isEnabled)
        controller.windows = { [.init(id: 31, frame: .init(x: 3, y: 0, width: 1, height: 1))] }
        let valid = controller.buildConnection(for: connection, scope: scope, worldPoint: .init(x: 2, y: 0), endpointTolerance: 0.006)
        state.snapshot?.balloons = []
        try click(valid.items[1])
        state.snapshot = snapshot(connection)
        state.snapshot?.connections = []
        try click(valid.items[1])
    }

    func testMidpointMenusAndBalloonRopesKeepOnlyDisconnect() {
        let controller = ContextMenuController(), scope = NSObject()
        XCTAssertEqual(controller.buildConnection(for: rope(), scope: scope, worldPoint: .init(x: 1, y: 1), endpointTolerance: 0.006).items.count, 1)
        XCTAssertEqual(controller.buildConnection(for: rope(window: false), scope: scope, worldPoint: .init(x: 2, y: 0), endpointTolerance: 0.006).items.count, 1)
    }

    func testInjectedDragKeepsPressPolylinePositionAndCancelsOnSceneChange() {
        let router = InputRouter(), scope = NSObject(), connection = rope()
        var state = ConnectionInteractionState(snapshot: snapshot(connection), scope: scope)
        var starts: [ConnectionDragRequest] = [], moves: [Vector2] = [], endings: [Bool] = []
        router.snapshot = { state.snapshot }
        router.connectionState = { state }
        router.toWorld = { .init(x: Double($0.x), y: Double($0.y)) }
        router.visibleScopedConnectionAt = { _ in .init(connection: connection, scope: scope) }
        router.beginConnectionDrag = { starts.append($0); return true }
        router.moveConnectionDrag = { point, owner in XCTAssertTrue(owner === scope); moves.append(point) }
        router.endConnectionDrag = { owner, cancelled in XCTAssertTrue(owner === scope); endings.append(cancelled) }
        router.send = { _ in XCTFail("rope drag cannot use balloon grab commands") }
        router.mouseDown(at: .init(x: 0.5, y: 0.5), modifiers: [], rightButton: false)
        router.mouseDragged(to: .init(x: 0.7, y: 0.9), modifiers: [])
        XCTAssertEqual(starts.count, 1); XCTAssertEqual(starts[0].segmentFraction, 0.5)
        XCTAssertEqual(moves.count, 1)
        state.scope = NSObject()
        router.mouseDragged(to: .init(x: 0.8, y: 1), modifiers: [])
        XCTAssertEqual(endings, [true]); XCTAssertFalse(router.isActive)
        router.mouseUp(at: .init(x: 0.8, y: 1), modifiers: [])
        XCTAssertEqual(endings.count, 1)
    }

    func testInjectedDragReleaseAndReplacementEndExactlyOnce() {
        let router = InputRouter(), scope = NSObject(), connection = rope()
        let state = ConnectionInteractionState(snapshot: snapshot(connection), scope: scope)
        router.snapshot = { state.snapshot }; router.connectionState = { state }
        router.toWorld = { .init(x: Double($0.x), y: Double($0.y)) }
        router.visibleScopedConnectionAt = { _ in .init(connection: connection, scope: scope) }
        router.beginConnectionDrag = { _ in true }; router.moveConnectionDrag = { _, _ in }
        var endings: [Bool] = []
        router.endConnectionDrag = { _, cancelled in endings.append(cancelled) }
        let point = NSPoint(x: 1, y: 1)
        router.mouseDown(at: point, modifiers: [], rightButton: false)
        router.mouseUp(at: point, modifiers: [])
        router.mouseUp(at: point, modifiers: [])
        XCTAssertEqual(endings, [false])
        router.mouseDown(at: point, modifiers: [], rightButton: false)
        router.mouseDown(at: point, modifiers: [], rightButton: true)
        XCTAssertEqual(endings, [false, true])
    }

    func testNoBackendDockAndBalloonPriorityDoNotStartRopeDrag() {
        let router = InputRouter(), scope = NSObject(), connection = rope()
        router.snapshot = { self.snapshot(connection) }
        router.toWorld = { .init(x: Double($0.x), y: Double($0.y)) }
        router.visibleScopedConnectionAt = { _ in .init(connection: connection, scope: scope) }
        router.mouseDown(at: .init(x: 1, y: 1), modifiers: [], rightButton: false)
        XCTAssertFalse(router.isActive)
        router.beginConnectionDrag = { _ in XCTFail("balloon and protected presses must take precedence"); return true }
        router.moveConnectionDrag = { _, _ in }; router.endConnectionDrag = { _, _ in }
        router.allowsNewPress = { _ in false }
        router.mouseDown(at: .init(x: 1, y: 1), modifiers: [], rightButton: false)
        XCTAssertFalse(router.isActive)
        router.allowsNewPress = { _ in true }
        var sent: [WorldCommand] = []; router.send = { sent += $0 }
        router.mouseDown(at: .zero, modifiers: [], rightButton: false)
        XCTAssertEqual(sent, [.grabBegin(id: 7, worldPoint: .zero)])
        router.mouseUp(at: .zero, modifiers: [])
    }
}
