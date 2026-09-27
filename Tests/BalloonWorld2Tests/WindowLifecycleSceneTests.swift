import XCTest
import BalloonCore
@testable import BalloonWorld2

/// Q10在2.x离屏场景上的短门：关闭和最小化解除连接，离屏未确认只停力，回到窗口列表后按原因决定是否恢复。
final class WindowLifecycleSceneTests: XCTestCase {
    private let step = 1.0 / 240.0

    func testRetainedOffscreenKeepsStableWindowIDAndReturnRestoresForce() throws {
        let window = self.window(20, x: 2)
        let scene = try makeScene([window], connect: [20])
        let before = try XCTUnwrap(bands(scene).first)
        _ = try scene.step(realElapsed: step, obstacles: ObstacleSnapshot(windowLifecycleEvents: [
            WindowLifecycleEvent(windowID: 20, reason: .retainedOffscreen)]))
        let absent = try XCTUnwrap(bands(scene).first)
        XCTAssertEqual(absent.windowID, 20)
        XCTAssertFalse(absent.isActive)
        XCTAssertEqual(absent.endpointB, before.endpointB)
        XCTAssertTrue(absent.points.isEmpty)
        _ = try scene.step(realElapsed: step, obstacles: ObstacleSnapshot(windows: [window]))
        let restored = try XCTUnwrap(bands(scene).first)
        XCTAssertEqual(restored.windowID, 20)
        XCTAssertTrue(restored.isActive)
        XCTAssertEqual(restored.points.count, 8)
    }

    func testUnconfirmedAbsenceKeepsTheConnectionUntilTheWindowReturns() throws {
        let window = self.window(20, x: 2)
        let scene = try makeScene([window], connect: [20])
        _ = try scene.step(realElapsed: step, obstacles: ObstacleSnapshot(windowLifecycleEvents: [
            WindowLifecycleEvent(windowID: 20, reason: .unconfirmed)]))
        let absent = try XCTUnwrap(bands(scene).first)
        XCTAssertEqual(absent.windowID, 20)
        XCTAssertFalse(absent.isActive)
        _ = try scene.step(realElapsed: step, obstacles: ObstacleSnapshot(windows: [window]))
        XCTAssertTrue(try XCTUnwrap(bands(scene).first).isActive)
    }

    func testMinimizedEventDisconnectsAndLaterListingDoesNotRestore() throws {
        let window = self.window(20, x: 2)
        let scene = try makeScene([window], connect: [20])
        _ = try scene.step(realElapsed: step, obstacles: ObstacleSnapshot(windowLifecycleEvents: [
            WindowLifecycleEvent(windowID: 20, reason: .minimized)]))
        XCTAssertTrue(try bands(scene).isEmpty)
        _ = try scene.step(realElapsed: step, obstacles: ObstacleSnapshot(windows: [window]))
        XCTAssertTrue(try bands(scene).isEmpty)
    }

    func testClosedEventDisconnectsAndLaterListingDoesNotRestore() throws {
        let window = self.window(20, x: 2)
        let scene = try makeScene([window], connect: [20])
        _ = try scene.step(realElapsed: step, obstacles: ObstacleSnapshot(windowLifecycleEvents: [
            WindowLifecycleEvent(windowID: 20, reason: .closed)]))
        XCTAssertTrue(try bands(scene).isEmpty)
        _ = try scene.step(realElapsed: step, obstacles: ObstacleSnapshot(windows: [window]))
        XCTAssertTrue(try bands(scene).isEmpty)
    }

    func testMinimizedEventAfterRetainedOffscreenDisconnectsTheKeptBand() throws {
        let window = self.window(20, x: 2)
        let scene = try makeScene([window], connect: [20])
        _ = try scene.step(realElapsed: step, obstacles: ObstacleSnapshot(windowLifecycleEvents: [
            WindowLifecycleEvent(windowID: 20, reason: .retainedOffscreen)]))
        XCTAssertEqual(try bands(scene).map(\.windowID), [20])
        _ = try scene.step(realElapsed: step, obstacles: ObstacleSnapshot(windowLifecycleEvents: [
            WindowLifecycleEvent(windowID: 20, reason: .minimized)]))
        XCTAssertTrue(try bands(scene).isEmpty)
    }

    func testDeferredCloseLosesWhenTheWindowIsListedOnTheCommittingFrame() throws {
        let first = window(20, x: 2)
        let second = window(30, x: 3)
        let scene = try makeScene([first, second], connect: [20, 30])
        _ = try scene.step(realElapsed: 0.001, obstacles: ObstacleSnapshot(windows: [second], removedWindowIDs: [20]))
        XCTAssertEqual(try bands(scene).map(\.windowID), [20, 30])
        _ = try scene.step(realElapsed: step, obstacles: ObstacleSnapshot(windows: [held(first), held(second)]))
        let restored = try bands(scene)
        XCTAssertEqual(restored.map(\.windowID), [20, 30])
        XCTAssertTrue(restored.allSatisfy(\.isActive))
    }

    func testSameFramePresenceBeatsCloseAndClosedBeatsMinimized() throws {
        let scene = try makeScene([window(10, x: 1), window(20, x: 2), window(30, x: 3)], connect: [20, 30])
        _ = try scene.step(realElapsed: step, obstacles: ObstacleSnapshot(
            windows: [held(window(30, x: 3))],
            windowLifecycleEvents: [
                WindowLifecycleEvent(windowID: 20, reason: .minimized),
                WindowLifecycleEvent(windowID: 20, reason: .closed),
                WindowLifecycleEvent(windowID: 30, reason: .closed),
                WindowLifecycleEvent(windowID: 10, reason: .retainedOffscreen),
            ]))
        let surviving = try bands(scene)
        XCTAssertEqual(surviving.map(\.windowID), [30])
        XCTAssertTrue(surviving[0].isActive)
    }

    func testCompactionDoesNotRetargetTheSurvivingConnection() throws {
        let kept = window(30, x: 3)
        let scene = try makeScene([window(10, x: 1), window(20, x: 2), kept], connect: [20, 30])
        let original = try XCTUnwrap(bands(scene).last)
        XCTAssertEqual(original.windowID, 30)
        _ = try scene.step(realElapsed: step, obstacles: ObstacleSnapshot(
            windows: [held(kept)],
            windowLifecycleEvents: [
                WindowLifecycleEvent(windowID: 10, reason: .retainedOffscreen),
                WindowLifecycleEvent(windowID: 20, reason: .minimized),
            ]))
        let surviving = try bands(scene)
        XCTAssertEqual(surviving.map(\.windowID), [30])
        XCTAssertTrue(surviving[0].isActive)
        XCTAssertEqual(surviving[0].endpointB, original.endpointB)
    }

    private func window(_ id: Int, x: Double) -> WindowObstacle {
        WindowObstacle(id: id, frame: BoardRect(x: x, y: 0, width: 0.2, height: 0.2))
    }

    private func held(_ window: WindowObstacle) -> WindowObstacle {
        var held = window
        held.previousFrame = window.frame
        return held
    }

    private func bands(_ scene: World2FixedScene) throws -> [ConnectionSnapshot] {
        try scene.renderSnapshotConnections().connections
            .filter { $0.kind == .rubberBandWindow }
            .sorted { ($0.windowID ?? -1) < ($1.windowID ?? -1) }
    }

    private func makeScene(_ windows: [WindowObstacle], connect: [Int]) throws -> World2FixedScene {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        let data = try Data(contentsOf: root.appendingPathComponent("Resources/meshes/round.balloonmesh"))
        let asset = try BalloonMeshAsset.load(data)
        var settings = PhysicsSettings()
        settings.gravity = 0
        let tuning = World2FixedScene.ConnectionTuning(stiffness: 1, dampingRatio: 0.9,
                                                        activationLength: 0.001, bindDuration: 1)
        let scene = try World2FixedScene(bodies: [.init(id: 7, asset: asset)], settings: settings,
                                         obstacles: ObstacleSnapshot(windows: windows), connectionTuning: tuning)
        _ = try scene.step(realElapsed: 0, commands: connect.map {
            .connectToWindow(id: 7, windowID: $0, localPoint: Vector2(x: 0.1, y: 0.1))
        })
        return scene
    }
}
