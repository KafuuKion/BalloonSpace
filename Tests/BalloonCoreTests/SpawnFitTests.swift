import Testing
import Foundation
@testable import BalloonCore

/// 出生点两段式、出生斜坡，与「装不下且真被压出自交才换后方层」（交接段第十一节，
/// 第三段的判据按编排者2026-09-18 定案改成事后判定）。
///
/// 交接段第十节的复现：一条全宽横带窗口早就在，然后出生一只 notes——覆盖 0.62（留白 286 mm）干净，
/// 0.63（留白 279 mm）第 0 帧就有真交错，**与 seed 无关**，因为出生点走的是
/// `leastOverlappingSpawn` 的确定性网格扫描。气球标准包围盒 366×307 mm。
///
/// **为什么判据不能只看「留白装不装得下」**：覆盖 0.8 的居中窗口下，留白 122×79 mm 同样装不下
/// 281 mm 的 round，但 round 只是被压扁、不自交，而那正是需求方已验收的互动（决策169）。
/// 两者按「装不下的比例」排序还是反的（notes 0.63 只压掉 9%，round 0.8 压掉 56%），
/// 所以判据落在**结果**上：压出真自交的才躲到后面去。
/// （2026-12-05：上一段的 round 例已被 v1 最大挤压、Q64 与用户 2026-10-30「被覆盖就直接触发退避」取代——
/// 超出最大挤压的 round 退到后方层；最大挤压以内才先压窄。见下面两条 round 用例。）
///
/// 这一组用例钉的是几何判据，不是观感：轮廓两段之间真正相交的边对数。
@Suite final class SpawnFitTests {
    /// 13.6 英寸 1:8 等效区域，与密排试验、`notes_spawn_main`、`CoveredScreenTests` 同一块。
    private let board = BoardRect(x: 0, y: 0, width: 2.317, height: 1.506)

    private func loadAsset(_ shape: String) throws -> BalloonMeshAsset {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Resources/meshes/\(shape).balloonmesh")
        return try BalloonMeshAsset.load(try Data(contentsOf: url))
    }

    /// 全宽横带，竖向占 `fraction`、上下各留一条。**`previousFrame` 填成与当前相同**＝「窗口早就在」，
    /// 这是需求方给的复现条件：新的是气球不是窗口。
    private func band(_ fraction: Double) -> WindowObstacle {
        let h = board.height * fraction
        var w = WindowObstacle(id: 1,
                               frame: BoardRect(x: board.minX, y: board.minY + (board.height - h) / 2,
                                                width: board.width, height: h),
                               velocity: .zero, layer: .normal, cornerRadius: 0.004)
        w.previousFrame = w.frame
        return w
    }

    /// 居中的方窗，覆盖 `coverage`（与 `CoveredScreenTests.centredWindow` 同一算式）。
    private func centredWindow(coverage: Double) -> WindowObstacle {
        let side = coverage.squareRoot()
        let w = board.width * side, h = board.height * side
        var win = WindowObstacle(id: 1,
                                 frame: BoardRect(x: (board.width - w) / 2, y: (board.height - h) / 2,
                                                  width: w, height: h),
                                 velocity: .zero, layer: .normal, cornerRadius: 0.01)
        win.previousFrame = win.frame
        return win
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
        var snap = try world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: commands)
        var guardCount = 0
        while snap.balloons.isEmpty && guardCount < 8 {
            snap = try world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: [])
            guardCount += 1
        }
        let id = try #require(snap.balloons.first?.id)
        return (world, snap, id)
    }

    /// 走到它换层为止，返回换层发生在第几帧（从出生那一帧算 0）；`limit` 帧内没换返回 -1。
    @discardableResult
    private func stepUntilBehind(_ world: PhysicsWorld, _ obstacles: ObstacleSnapshot,
                                 from snap: WorldSnapshot, limit: Int) throws -> (frame: Int, snap: WorldSnapshot) {
        var s = snap
        if s.balloons.first?.layer == .behind { return (0, s) }
        for f in 1...limit {
            s = try world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: [])
            if s.balloons.first?.layer == .behind { return (f, s) }
        }
        return (-1, s)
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

    /// **覆盖 0.82 的横带下出生 notes：被压出自交，必须在观察窗口内换到后方层。**
    /// 改前实测第 0 帧 5 对真交错、尾段 60 帧均值 4.00 对、永不自解
    /// （`notes_spawn_main --scene band:0.82`），而且一直留在普通层被窗口按着。
    @Test func testNotesCrushedIntoItselfMovesToTheBehindLayer() throws {
        let asset = try loadAsset("notes")
        let obstacles = snapshot([band(0.82)])
        let (world, snap, id) = try spawn(.notes, asset: asset, obstacles: obstacles)
        let moved = try stepUntilBehind(world, obstacles, from: snap, limit: PhysicsWorld.spawnSelfIntersectionCheckFrames)
        #expect(moved.frame >= 0, "覆盖0.82的横带下出生的 notes 在\(PhysicsWorld.spawnSelfIntersectionCheckFrames)帧内没换到后方层")
        // 换层之后窗口不再按着它，再跑一段，交错必须散掉
        var s = moved.snap
        for _ in 0..<120 { s = try world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: []) }
        let body = try #require(world.body(of: id))
        #expect(noteCrossings(body) == 0, "换到后方层 2 秒之后仍然有真交错")
    }

    /// **没有空间的球退到（或生在）后方层、不被压扁，窗口撤走后回普通层。**
    ///
    /// 现行需求：v1 最大挤压（默认滑块 50＝最多压窄一半，再深就退避）、Q64「完全覆盖也退」、
    /// 用户 2026-10-30「被覆盖就直接触发退避」；取代了旧判据所依据的决策169「压扁不自交就留在普通层」。
    /// 覆盖 0.8 的居中窗口留白只有 122×79 mm，281 mm 的 round 要压掉七成以上才放得进去，
    /// 超出最大挤压，不属于「有空间先压窄」。（2026-12-05 改判据：原断言要求它留在普通层并被压扁。）
    @Test func testRoundWithNoRoomUnderAWindowRetreatsUnsquashedAndReturns() throws {
        let obstacles = snapshot([centredWindow(coverage: 0.8)])
        let (world, snap, id) = try spawn(.round, asset: nil, obstacles: obstacles)
        var s = snap
        var worstDeficit = try #require(world.body(of: id)).standardAreaDeficit()
        for _ in 0..<120 {
            s = try world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: [])
            worstDeficit = max(worstDeficit, try #require(world.body(of: id)).standardAreaDeficit())
        }
        print("[spawnfit] round under 0.8 window: birth layer \(snap.balloons.first!.layer), after 120 frames \(s.balloons.first!.layer), worst deficit \(worstDeficit)")
        #expect(s.balloons.first?.layer == .behind, "没有空间的 round 应退到或生在后方层（实为 \(String(describing: s.balloons.first?.layer))）")
        #expect(worstDeficit < 0.02, "退避不该先把它压扁（最大面积亏空 \(worstDeficit)）")

        let clear = snapshot([], timestamp: 10)
        var back = -1
        for f in 0..<60 {
            s = try world.step(realElapsed: 1.0 / 60.0, obstacles: clear, commands: [])
            if s.balloons.first?.layer == .normal { back = f; break }
        }
        #expect(back >= 0, "窗口撤走 60 帧后仍没回到普通层")
    }

    /// **有空间先压窄：留白放得下压窄后的球，就留在普通层被压窄，不退避。**
    ///
    /// 现行需求：v1 最大挤压——压窄量在最大挤压（默认滑块 50＝最多压窄一半）以内时先压窄，超出才退避。
    /// 覆盖 0.72 的全宽横带留白 211 mm，302 mm 高的 round 压窄约三成即可放进去，在最大挤压以内。
    /// 横带「早就在」：先让世界看见它 10 帧再出生，否则它对世界是新窗口，按用户 2026-10-30
    /// 「被覆盖就直接触发退避」走新窗口深压退避（那是另一条要求，这里不测）。
    /// （2026-12-05 从原「压扁的 round 留在普通层」拆出：原用例的 79 mm 留白超出最大挤压，不属本条。）
    @Test func testRoundWithRoomWithinMaxSqueezeIsNarrowedInTheNormalLayer() throws {
        let obstacles = snapshot([band(0.72)])
        var settings = PhysicsSettings()
        settings.maxBalloonCount = 8
        let world = PhysicsWorld(settings: settings, rng: RandomSource(seed: 7))
        for _ in 0..<10 { _ = try world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: []) }
        var s = try world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles,
                               commands: [.addBalloon(shape: .round, color: .ice, count: 1)])
        var guardCount = 0
        while s.balloons.isEmpty && guardCount < 8 {
            s = try world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: [])
            guardCount += 1
        }
        let id = try #require(s.balloons.first?.id)
        #expect(s.balloons.first?.layer == .normal, "留白 211 mm 放得下压窄后的 round，该生在普通层")
        for f in 1...180 {
            s = try world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: [])
            if s.balloons.first?.layer != .normal {
                Issue.record("第 \(f) 帧换到了 \(String(describing: s.balloons.first?.layer))：在最大挤压以内不该退避")
                break
            }
        }
        let body = try #require(world.body(of: id))
        print("[spawnfit] round in 211 mm margin: deficit \(body.standardAreaDeficit()), box \(body.solverBoundingBox)")
        #expect(body.standardAreaDeficit() > 0.02, "它确实被压窄了（面积亏空 \(body.standardAreaDeficit())）")
        #expect(body.solverBoundingBox.height <= board.height * (1 - 0.72) / 2 + 0.003, "压窄后放在留白里（高 \(body.solverBoundingBox.height) m）")
    }

    /// **留白装得下的照旧生在普通层；被压出自交换到后层的，窗口撤走后要回得来。**
    @Test func testBehindSpawnedBalloonComesBackWhenTheWindowLeaves() throws {
        let asset = try loadAsset("notes")

        let (_, roomy, _) = try spawn(.notes, asset: asset, obstacles: snapshot([band(0.40)]))
        #expect(roomy.balloons.first?.layer == .normal, "留白452 mm放得下307 mm的气球，该生在普通层")

        let tightObstacles = snapshot([band(0.82)])
        let (world, tight, _) = try spawn(.notes, asset: asset, obstacles: tightObstacles)
        let moved = try stepUntilBehind(world, tightObstacles, from: tight,
                                    limit: PhysicsWorld.spawnSelfIntersectionCheckFrames)
        #expect(moved.frame >= 0, "该换到后方层")

        // 窗口撤走 → 重叠比降到 0，按决策187 的口径回普通层
        let clear = snapshot([], timestamp: 10)
        var back = -1
        var snap = moved.snap
        for f in 0..<30 {
            snap = try world.step(realElapsed: 1.0 / 60.0, obstacles: clear, commands: [])
            if snap.balloons.first?.layer == .normal { back = f; break }
        }
        #expect(back >= 0, "窗口撤走30帧后仍没回到普通层")
    }

    /// 用户显式摆过层级的球不能被这条新的返回路径误归还（IF-6，决策165）。
    /// `setLayer` 会 `retreat.reset()`，`isSpawnedBehind` 一并清掉，于是它就停在用户选的那一层。
    @Test func testManuallyPlacedBalloonIsNotReturnedByTheSpawnBehindPath() throws {
        let asset = try loadAsset("notes")
        let obstacles = snapshot([band(0.82)])
        let (world, tight, id) = try spawn(.notes, asset: asset, obstacles: obstacles)
        let moved = try stepUntilBehind(world, obstacles, from: tight,
                                    limit: PhysicsWorld.spawnSelfIntersectionCheckFrames)
        #expect(moved.frame >= 0)

        var snap = try world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles,
                              commands: [.setLayer(ids: [id], layer: .behind)])
        let clear = snapshot([], timestamp: 10)
        for _ in 0..<120 { snap = try world.step(realElapsed: 1.0 / 60.0, obstacles: clear, commands: []) }
        #expect(snap.balloons.first?.layer == .behind, "用户手动摆的后方层被自动归还了")
    }

    // testSwitchingOffKeepsTheOldNormalLayerSpawn was retired 2026-12-05 (known-issue review,
    // docs/reviews/known-issues-20261205.md). It was an A/B back to decision 164 (a balloon pressed past
    // self-intersection at birth stays on the normal layer when `spawnBehindWhenNoRoom` is off). That
    // behaviour is superseded: v1 max squeeze, Q64 (2026-09-24: a balloon fully covered by a window also
    // retreats) and the user's 2026-10-30 rule "被覆盖就直接触发退避，不反复计算"
    // (data/investigations/external-agent-handover-20261030/external-agent-progress-20261030/PROGRESS.md:12)
    // send it behind through the ordinary retreat whatever this switch says. Measured on both backends with
    // the switch off: the reference balloon leaves the normal layer within 30 frames, and on the App's World
    // the App's placement already births it behind (retreated, spawned behind) under the 0.82 band.
    // The switch's remaining effect (the post-birth self-intersection watch) is covered by
    // testWatchWindowClosesAfterTheFirstFrames.

    /// 观察窗口只开这么几帧：窗口走完之后再自交就不归这条管了（免得运行期的自交把球莫名其妙送到后面）。
    @Test func testWatchWindowClosesAfterTheFirstFrames() throws {
        let asset = try loadAsset("notes")
        // 先在没有窗口的地方出生（留白装得下 → 压根不挂观察窗口）
        let clear = snapshot([])
        let (world, snap, _) = try spawn(.notes, asset: asset, obstacles: clear)
        #expect(snap.balloons.first?.layer == .normal)
        // 之后再压上一条横带：它已经不在观察窗口里了，只会走退避那几条判据，不会走出生这条
        let tight = snapshot([band(0.82)], timestamp: 1)
        var s = snap
        for _ in 0..<PhysicsWorld.spawnSelfIntersectionCheckFrames {
            s = try world.step(realElapsed: 1.0 / 60.0, obstacles: tight, commands: [])
        }
        // 这里不断言层级（退避可能自己把它挪走），只断言「出生那条路已经关了」
        #expect((world.spawnFitWatchFrames(of: try #require(s.balloons.first?.id))) == 0)
    }
}
