import XCTest
import BalloonCore
@testable import BalloonSpace

final class ConnectionRestorationTests: XCTestCase {
    private let display = DisplayRegion(id: 1, frame: BoardRect(x: 0, y: 0, width: 2.4, height: 1.6))
    private let window = WindowObstacle(id: 77, frame: BoardRect(x: 1.1, y: 0.45, width: 0.5, height: 0.4))

    private func makeWorld() -> PhysicsWorld {
        var settings = PhysicsSettings()
        settings.gravity = 0
        settings.skinLeakEnabled = false
        settings.nozzleLeakEnabled = false
        return PhysicsWorld(settings: settings, rng: RandomSource(seed: 221))
    }

    private func connectedSnapshot(in world: PhysicsWorld) throws -> (WorldSnapshot, ObstacleSnapshot) {
        let obstacles = ObstacleSnapshot(timestamp: 0, displays: [display], windows: [window])
        var snapshot = try world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles,
                                  commands: [.addBalloon(shape: .round, color: .ice, count: 3)])
        snapshot = try world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: [])
        let ids = snapshot.balloons.map(\.id)
        XCTAssertEqual(ids.count, 3)
        snapshot = try world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: [
            .connect(idA: ids[0], idB: ids[1]),
            .bindForever(ids: ids),
            .connectToWindow(id: ids[2], windowID: window.id, localPoint: Vector2(x: 0.25, y: 0.20))
        ])
        return (snapshot, obstacles)
    }

    /// 覆盖真正的「保存→分帧重生→按实际新ID补连接」入口。改前只保存普通橡皮筋，
    /// 共享气嘴与窗口连接都会消失；而且现有`connectionCommands`不区分连接类型。
    func testRestoreAfterIDsChangePreservesAllSupportedConnectionKinds() throws {
        let world = makeWorld()
        let (before, obstacles) = try connectedSnapshot(in: world)
        XCTAssertEqual(before.connections.count, 2)
        XCTAssertEqual(before.sharedNozzleNodes.count, 1)

        let saved = WorldPersistence.saved(from: before, windows: obstacles.windows)
        XCTAssertEqual(saved.connections.filter { $0.kind == ConnectionSnapshot.Kind.rubberBandBalloon.rawValue }.count, 1)
        XCTAssertEqual(saved.connections.filter { $0.kind == ConnectionSnapshot.Kind.rubberBandWindow.rawValue }.count, 1)
        XCTAssertEqual(saved.connections.filter { $0.kind == "sharedNozzle" }.count, 1)

        let oldIDs = Set(before.balloons.map(\.id))
        let restore = WorldPersistence.restoreCommands(from: saved, available: [.round], colors: [.ice], limit: 20)
        XCTAssertEqual(restore.count, 3)
        var rebuilding = try world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles,
                                    commands: before.balloons.map { .removeBalloon(id: $0.id) } + restore)
        XCTAssertNil(WorldPersistence.connectionCommandsIfReady(from: saved, replacing: oldIDs,
                                                                 restoredCount: restore.count,
                                                                 snapshot: rebuilding,
                                                                 windows: obstacles.windows),
                     "首帧最多出生2只，不能用不完整ID表提前连接")
        rebuilding = try world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: [])
        let connectionCommands = try XCTUnwrap(
            WorldPersistence.connectionCommandsIfReady(from: saved, replacing: oldIDs,
                                                        restoredCount: restore.count,
                                                        snapshot: rebuilding,
                                                        windows: obstacles.windows))
        let newIDs = Set(rebuilding.balloons.map(\.id).filter { !oldIDs.contains($0) })
        XCTAssertEqual(newIDs.count, 3)
        XCTAssertTrue(connectionCommands.allSatisfy { command in
            switch command {
            case let .connect(a, b): return newIDs.contains(a) && newIDs.contains(b)
            case let .connectToWindow(id, _, _): return newIDs.contains(id)
            case let .bindForever(ids): return Set(ids).isSubset(of: newIDs)
            default: return false
            }
        })

        let after = try world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: connectionCommands)
        XCTAssertEqual(after.connections.filter { $0.kind == .rubberBandBalloon }.count, 1)
        XCTAssertEqual(after.connections.filter { $0.kind == .rubberBandWindow }.count, 1)
        XCTAssertEqual(after.sharedNozzleNodes.count, 1)
        let shared = try XCTUnwrap(after.sharedNozzleNodes.first)
        XCTAssertEqual(Set(shared.members), newIDs)
    }

    /// 已关闭或已被过滤掉的窗口没有实际目标，恢复时只跳过这一条窗口连接；
    /// 同一存档里的气球连接与共享气嘴仍应恢复。
    func testMissingWindowSkipsOnlyWindowConnection() throws {
        let world = makeWorld()
        let (before, obstacles) = try connectedSnapshot(in: world)
        let saved = WorldPersistence.saved(from: before, windows: obstacles.windows)
        let ids: [BalloonID] = [101, 102, 103]
        let commands = WorldPersistence.connectionCommands(from: saved, ids: ids, windows: [])
        XCTAssertFalse(commands.contains { if case .connectToWindow = $0 { return true }; return false })
        XCTAssertTrue(commands.contains { if case .connect = $0 { return true }; return false })
        XCTAssertTrue(commands.contains { if case .bindForever = $0 { return true }; return false })
    }

    /// 旧版连接记录只有kind/indexA/indexB。新增可选字段后仍须能解码并恢复原有橡皮筋。
    func testLegacySavedConnectionWithoutNewFieldsStillRestores() throws {
        let balloons = [
            WorldPersistence.SavedBalloon(shape: "round", color: .ice, x: 0.4, y: 0.5, fill: 1,
                                          species: .air, tied: true, autoInflating: false, layer: "normal"),
            WorldPersistence.SavedBalloon(shape: "round", color: .rose, x: 1.4, y: 0.5, fill: 1,
                                          species: .air, tied: true, autoInflating: false, layer: "normal")
        ]
        let original = WorldPersistence.SavedWorld(
            savedAt: Date(), balloons: balloons,
            connections: [.init(kind: ConnectionSnapshot.Kind.rubberBandBalloon.rawValue,
                                indexA: 0, indexB: 1)])
        let decoded = try JSONDecoder().decode(WorldPersistence.SavedWorld.self,
                                               from: JSONEncoder().encode(original))
        XCTAssertEqual(WorldPersistence.connectionCommands(from: decoded, ids: [41, 42]),
                       [.connect(idA: 41, idB: 42)])
    }
}
