import XCTest
@testable import BalloonCore

/// 出生点两段式与出生斜坡（状态文件交接段第十一节）。
///
/// 交接段第十节的复现：一条全宽横带窗口早就在，然后出生一只 notes——覆盖 0.62（留白 286 mm）干净，
/// 0.63（留白 279 mm）第 0 帧就有真交错，**与 seed 无关**，因为出生点走的是
/// `leastOverlappingSpawn` 的确定性网格扫描。气球标准包围盒 366×307 mm，
/// 也就是「留白装不下气球」时 100% 触发。真因 (a)：出生点选取不检查留白装不装得下。
///
/// 这一组用例钉的是**几何判据**，不是观感：轮廓两段之间真正相交的边对数。
/// notes 的资产只有一条 96 点轮廓（一个 blob 腔加气嘴），标准态是简单多边形，
/// 所以任意两段之间的边交叉在静态下必然为 0，非 0 就是真交错。
final class SpawnFitTests: XCTestCase {
    /// 13.6 英寸 1:8 等效区域，与密排试验、`notes_spawn_main` 同一块。
    private let board = BoardRect(x: 0, y: 0, width: 2.317, height: 1.506)

    private func loadAsset(_ shape: String) throws -> BalloonMeshAsset {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Resources/meshes/\(shape).balloonmesh")
        return try BalloonMeshAsset.load(try Data(contentsOf: url))
    }

    /// 全宽横带，竖向占 `fraction`、上下各留一条。**`previousFrame` 填成与当前相同**＝「窗口早就在」，
    /// 这是需求方给的复现条件：新的是气球不是窗口（不填会让决策173 的斜坡把头 0.25 秒的接触整体缩小）。
    private func band(_ fraction: Double) -> WindowObstacle {
        let h = board.height * fraction
        var w = WindowObstacle(id: 1,
                               frame: BoardRect(x: board.minX, y: board.minY + (board.height - h) / 2,
                                                width: board.width, height: h),
                               velocity: .zero, layer: .normal, cornerRadius: 0.004)
        w.previousFrame = w.frame
        return w
    }

    private func snapshot(_ windows: [WindowObstacle], timestamp: Double = 0) -> ObstacleSnapshot {
        ObstacleSnapshot(timestamp: timestamp, displays: [DisplayRegion(id: 1, frame: board)], windows: windows)
    }

    /// 出生一只指定形状的球并返回世界、快照与它的编号。
    private func spawn(_ shape: BalloonShape, asset: BalloonMeshAsset?, obstacles: ObstacleSnapshot)
        throws -> (PhysicsWorld, WorldSnapshot, BalloonID) {
        var settings = PhysicsSettings()
        settings.maxBalloonCount = 8
        let world = PhysicsWorld(settings: settings, rng: RandomSource(seed: 7))
        var commands: [WorldCommand] = []
        if let asset { commands.append(.registerMesh(asset)) }
        commands.append(.addBalloon(shape: shape, color: .ice, count: 1))
        var snap = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: commands)
        var guardCount = 0
        while snap.balloons.isEmpty && guardCount < 8 {
            snap = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: [])
            guardCount += 1
        }
        let id = try XCTUnwrap(snap.balloons.first?.id)
        return (world, snap, id)
    }

    // MARK: - 判据

    /// notes 轮廓的三个部件（顶点编号写死，与 `scripts/dev/notes_spawn_main.swift` 同一口径）。
    private static let leftNote: Set<Int> = Set(72...95).union(Set(0...17))
    private static let rightNote: Set<Int> = Set(23...56)
    private static let beam: Set<Int> = Set(18...22).union(Set(57...71))

    /// 两段顶点链之间真正相交的边对数（只算两端都落在各自集合里的边）。
    private func chainCrossings(_ b: SoftBalloon, _ a: Set<Int>, _ c: Set<Int>) -> Int {
        var n = 0
        for i in 0..<b.vertexCount where a.contains(i) && a.contains(b.nextVertex[i]) {
            let p1 = b.positions[i], p2 = b.positions[b.nextVertex[i]]
            for j in 0..<b.vertexCount where c.contains(j) && c.contains(b.nextVertex[j]) {
                if PolygonMath.segmentsIntersect(p1, p2, b.positions[j], b.positions[b.nextVertex[j]]) { n += 1 }
            }
        }
        return n
    }

    /// 「真交错」＝左音符×右音符 + 横梁×两个音符。
    private func noteCrossings(_ b: SoftBalloon) -> Int {
        chainCrossings(b, SpawnFitTests.leftNote, SpawnFitTests.rightNote)
            + chainCrossings(b, SpawnFitTests.beam, SpawnFitTests.leftNote)
            + chainCrossings(b, SpawnFitTests.beam, SpawnFitTests.rightNote)
    }

    // MARK: - 守门

    /// **覆盖 0.82 的横带下出生 notes，第 0 帧不许有真交错。**
    /// 改前实测第 0 帧 5 对、尾段 60 帧均值 4.00 对、永不自解（`notes_spawn_main --scene band:0.82`）。
    func testNotesSpawnedUnderABandHasNoCrossingAtFrameZero() throws {
        let asset = try loadAsset("notes")
        let (world, snap, id) = try spawn(.notes, asset: asset, obstacles: snapshot([band(0.82)]))
        let body = try XCTUnwrap(world.body(of: id))
        let crossings = noteCrossings(body)
        let layer = try XCTUnwrap(snap.balloons.first?.layer)
        XCTAssertEqual(crossings, 0,
                       "覆盖0.82的横带下出生，第0帧就有\(crossings)对真交错（层级\(layer.rawValue)）")
        // 留白 135 mm 装不下 307 mm 的气球，所以这一档走的必须是「生到后方层」那条路
        XCTAssertEqual(layer, .behind, "留白装不下时应当出生在后方层")
    }

    /// **留白装得下就生在普通层；装不下就生在后方层，窗口撤走后 N 帧内回普通层。**
    ///
    /// 0.40 档上下各留 452 mm，notes 的 307 mm 放得进去；0.82 档只剩 135 mm，放不进去。
    func testSpawnGoesBehindOnlyWhenTheGapCannotFitTheBalloon() throws {
        let asset = try loadAsset("notes")

        let (_, roomy, _) = try spawn(.notes, asset: asset, obstacles: snapshot([band(0.40)]))
        XCTAssertEqual(roomy.balloons.first?.layer, .normal, "留白452 mm放得下307 mm的气球，该生在普通层")

        let (world, tight, _) = try spawn(.notes, asset: asset, obstacles: snapshot([band(0.82)]))
        XCTAssertEqual(tight.balloons.first?.layer, .behind, "留白135 mm装不下，该生在后方层")

        // 窗口撤走 → 重叠比降到 0，按决策187 的口径回普通层
        let clear = snapshot([], timestamp: 10)
        var back = -1
        var snap = tight
        for f in 0..<30 {
            snap = world.step(realElapsed: 1.0 / 60.0, obstacles: clear, commands: [])
            if snap.balloons.first?.layer == .normal { back = f; break }
        }
        XCTAssertGreaterThanOrEqual(back, 0, "窗口撤走30帧后仍没回到普通层")
        // 回来之后也不该被自己的轮廓绊住
        let body = try XCTUnwrap(world.body(of: try XCTUnwrap(snap.balloons.first?.id)))
        XCTAssertEqual(noteCrossings(body), 0, "回到普通层之后出现了真交错")
    }

    /// 用户显式摆过层级的球不能被这条新的返回路径误归还（IF-6，决策165）。
    /// `setLayer` 会 `retreat.reset()`，`isSpawnedBehind` 一并清掉，于是它就停在用户选的那一层。
    func testManuallyPlacedBalloonIsNotReturnedByTheSpawnBehindPath() throws {
        let asset = try loadAsset("notes")
        let (world, tight, id) = try spawn(.notes, asset: asset, obstacles: snapshot([band(0.82)]))
        XCTAssertEqual(tight.balloons.first?.layer, .behind)

        var snap = world.step(realElapsed: 1.0 / 60.0, obstacles: snapshot([band(0.82)]),
                              commands: [.setLayer(ids: [id], layer: .behind)])
        let clear = snapshot([], timestamp: 10)
        for _ in 0..<120 { snap = world.step(realElapsed: 1.0 / 60.0, obstacles: clear, commands: []) }
        XCTAssertEqual(snap.balloons.first?.layer, .behind, "用户手动摆的后方层被自动归还了")
    }

    /// 关掉开关即退回决策164 的行为（生在普通层的最小重叠处），给编排者留的一条 A/B。
    func testSwitchingOffKeepsTheOldNormalLayerSpawn() throws {
        PhysicsWorld.spawnBehindWhenNoRoom = false
        defer { PhysicsWorld.spawnBehindWhenNoRoom = true }
        let asset = try loadAsset("notes")
        let (_, snap, _) = try spawn(.notes, asset: asset, obstacles: snapshot([band(0.82)]))
        XCTAssertEqual(snap.balloons.first?.layer, .normal)
    }
}
