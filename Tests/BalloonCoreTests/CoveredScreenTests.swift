import XCTest
@testable import BalloonCore

/// 屏幕几乎被窗口盖满时的出生与退避（决策164、165）。
/// 需求方2026-09-17实机报告：「启动时目标显示器几乎全部占满，随机位置刷出的气球会高速闪烁并试图退避，
/// 但似乎退避不成功。还出现过气球始终退避不成功，而被窗口层挤压到屏幕边缘的极小空隙中，形态异常。」
final class CoveredScreenTests: XCTestCase {
    /// 13.6英寸1:8等效区域，与密排试验同口径。
    private let board = BoardRect(x: 0, y: 0, width: 2.317, height: 1.506)

    private func centredWindow(coverage: Double) -> WindowObstacle {
        let side = coverage.squareRoot()
        let w = board.width * side, h = board.height * side
        return WindowObstacle(id: 1,
                              frame: BoardRect(x: (board.width - w) / 2, y: (board.height - h) / 2,
                                               width: w, height: h),
                              velocity: .zero, layer: .normal, cornerRadius: 0.01)
    }

    private func makeWorld(coverage: Double, count: Int = 1)
        -> (PhysicsWorld, ObstacleSnapshot, WorldSnapshot) {
        var settings = PhysicsSettings()
        settings.maxBalloonCount = count + 4
        let world = PhysicsWorld(settings: settings, rng: RandomSource(seed: 9))
        let obstacles = ObstacleSnapshot(timestamp: 1,
                                         displays: [DisplayRegion(id: 1, frame: board)],
                                         windows: [centredWindow(coverage: coverage)])
        let snap = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles,
                              commands: [.addBalloon(shape: .round, color: .ice, count: count)])
        return (world, obstacles, snap)
    }

    private func boundingBox(_ b: BalloonSnapshot) -> BoardRect {
        var minX = Double.infinity, minY = Double.infinity, maxX = -Double.infinity, maxY = -Double.infinity
        for v in b.vertices {
            minX = Swift.min(minX, Double(v.x)); maxX = Swift.max(maxX, Double(v.x))
            minY = Swift.min(minY, Double(v.y)); maxY = Swift.max(maxY, Double(v.y))
        }
        return BoardRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
    }

    private func overlapArea(_ a: BoardRect, _ b: BoardRect) -> Double {
        let w = Swift.min(a.maxX, b.maxX) - Swift.max(a.minX, b.minX)
        let h = Swift.min(a.maxY, b.maxY) - Swift.max(a.minY, b.minY)
        return w > 0 && h > 0 ? w * h : 0
    }

    // MARK: - 出生兜底（决策164）

    /// 一个不压窗口的位置都找不到时，出生点要取「与窗口重叠面积最小」的那个，
    /// 而不是决策164之前的「第0次随机点」（那等于在整块区域上均匀随机，必然生在窗口正中）。
    func testSpawnFallsBackToTheLeastOverlappingSpot() {
        let window = centredWindow(coverage: 0.96)
        let (_, _, snap) = makeWorld(coverage: 0.96)
        let b = try! XCTUnwrap(snap.balloons.first)
        let box = boundingBox(b)
        let overlap = overlapArea(box, window.frame) / (box.width * box.height)

        // 对照：同一场景关掉兜底，出生点退回均匀随机
        PhysicsWorld.spawnLeastOverlapFallback = false
        defer { PhysicsWorld.spawnLeastOverlapFallback = true }
        var worstNaive = 0.0
        for seed in 1...8 {
            var settings = PhysicsSettings()
            settings.maxBalloonCount = 5
            let w2 = PhysicsWorld(settings: settings, rng: RandomSource(seed: UInt64(seed)))
            let obstacles = ObstacleSnapshot(timestamp: 1, displays: [DisplayRegion(id: 1, frame: board)],
                                             windows: [window])
            let s2 = w2.step(realElapsed: 1.0 / 60.0, obstacles: obstacles,
                             commands: [.addBalloon(shape: .round, color: .ice, count: 1)])
            guard let n = s2.balloons.first else { continue }
            let nb = boundingBox(n)
            worstNaive = Swift.max(worstNaive, overlapArea(nb, window.frame) / (nb.width * nb.height))
        }
        XCTAssertLessThan(overlap, worstNaive,
                          "兜底应当明显比均匀随机压得少（新\(overlap)，旧最差\(worstNaive)）")
        XCTAssertLessThan(overlap, 0.85, "96%覆盖下也不该整只球都埋在窗口里")
    }

    /// 覆盖率不高时行为逐位不变：能找到空位就一定用空位，兜底根本不参与。
    func testLowCoverageSpawnIsUnchanged() {
        let window = centredWindow(coverage: 0.30)
        let (_, _, snap) = makeWorld(coverage: 0.30)
        let b = try! XCTUnwrap(snap.balloons.first)
        XCTAssertEqual(overlapArea(boundingBox(b), window.frame), 0, accuracy: 1e-12,
                       "30%覆盖下有的是空位，不该压到窗口")
    }

    // MARK: - 「被压扁」退避（决策164）

    /// 半进半出的盲区：球被推到窗口边界上之后，遮盖比与被压宽度都够不着门限，
    /// 而这一层又还装得下一只球，于是三条判据一条都不成立、永远退不掉。
    /// 第三条判据直接量结果（面积亏空），把这个盲区补上。
    func testCrushedBalloonRetreatsEvenWhenCoverageAndSqueezeAreBothBelowThreshold() {
        var settings = PhysicsSettings()
        settings.maxBalloonCount = 24
        let world = PhysicsWorld(settings: settings, rng: RandomSource(seed: 9))
        let obstacles = ObstacleSnapshot(timestamp: 1, displays: [DisplayRegion(id: 1, frame: board)],
                                         windows: [centredWindow(coverage: 0.90)])
        var snap = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles,
                              commands: [.addBalloon(shape: .round, color: .ice, count: 20)])
        for _ in 0..<360 { snap = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: []) }
        let stuck = snap.balloons.filter { $0.layer == .normal }
        XCTAssertTrue(stuck.isEmpty, "90%覆盖下不该还有球卡在普通层被对夹（实测卡住\(stuck.count)只）")
        for b in snap.balloons {
            let body = try! XCTUnwrap(world.body(of: b.id))
            XCTAssertLessThan(body.standardAreaDeficit(), 0.2,
                              "退避之后面积应当恢复（气球\(b.id)仍亏空\(body.standardAreaDeficit())）")
        }
    }

    /// 退避之后不能来回抖：退避层不与窗口碰撞，面积一退避就恢复，
    /// 若返回判据看面积，球会立刻被放回普通层、又被压扁、又退避（实测600帧里301次）。
    /// 所以返回判据看的是**外因**：压着它的窗口还在不在身上。
    func testCrushedRetreatDoesNotOscillate() {
        var settings = PhysicsSettings()
        settings.maxBalloonCount = 24
        let world = PhysicsWorld(settings: settings, rng: RandomSource(seed: 9))
        let obstacles = ObstacleSnapshot(timestamp: 1, displays: [DisplayRegion(id: 1, frame: board)],
                                         windows: [centredWindow(coverage: 0.90)])
        var snap = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles,
                              commands: [.addBalloon(shape: .round, color: .ice, count: 20)])
        var previousLayer: [BalloonID: BalloonLayer] = [:]
        var flips = 0
        for _ in 0..<360 {
            snap = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: [])
            for b in snap.balloons {
                if let p = previousLayer[b.id], p != b.layer { flips += 1 }
                previousLayer[b.id] = b.layer
            }
        }
        // 每只球换一次层是应该的（普通层到退避层）；来回抖会远超这个数
        XCTAssertLessThanOrEqual(flips, 40, "6秒里一共换了\(flips)次层，说明在两层之间来回抖")
    }

    /// 撤走窗口之后要能回到普通层。
    func testCrushedBalloonComesBackWhenTheWindowLeaves() {
        var settings = PhysicsSettings()
        settings.maxBalloonCount = 24
        let world = PhysicsWorld(settings: settings, rng: RandomSource(seed: 9))
        let covered = ObstacleSnapshot(timestamp: 1, displays: [DisplayRegion(id: 1, frame: board)],
                                       windows: [centredWindow(coverage: 0.90)])
        var snap = world.step(realElapsed: 1.0 / 60.0, obstacles: covered,
                              commands: [.addBalloon(shape: .round, color: .ice, count: 20)])
        for _ in 0..<360 { snap = world.step(realElapsed: 1.0 / 60.0, obstacles: covered, commands: []) }
        XCTAssertTrue(snap.balloons.allSatisfy { $0.layer != .normal }, "先要都退避掉")
        let clear = ObstacleSnapshot(timestamp: 20, displays: [DisplayRegion(id: 1, frame: board)], windows: [])
        for _ in 0..<360 { snap = world.step(realElapsed: 1.0 / 60.0, obstacles: clear, commands: []) }
        let back = snap.balloons.filter { $0.layer == .normal }.count
        XCTAssertGreaterThan(back, snap.balloons.count / 2,
                             "窗口撤走6秒后大部分球该回到普通层（只回来\(back)只）")
    }

    // MARK: - 手动摆放层级（IF-6，决策165）

    /// 用户显式摆放不进退避状态机，所以它会一直留在那一层。
    func testSetLayerSticksAndIsNotUndoneByRetreat() {
        let (world, obstacles, snap) = makeWorld(coverage: 0.10)
        let id = try! XCTUnwrap(snap.balloons.first?.id)
        var s = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles,
                           commands: [.setLayer(ids: [id], layer: .behind)])
        XCTAssertEqual(s.balloons.first?.layer, .behind)
        for _ in 0..<300 { s = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: []) }
        XCTAssertEqual(s.balloons.first?.layer, .behind, "手动摆放的层级不该被自动逻辑改回去")
        // 再设回普通层
        s = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles,
                       commands: [.setLayer(ids: [id], layer: .normal)])
        XCTAssertEqual(s.balloons.first?.layer, .normal)
    }

    /// 一次给一批：多选时要全部生效。
    func testSetLayerAppliesToEveryGivenBalloon() {
        var (world, obstacles, snap) = makeWorld(coverage: 0.10, count: 3)
        // 每tick最多出生2只（`maxSpawnsPerTick`），要多走几帧才齐
        for _ in 0..<10 { snap = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: []) }
        let ids = snap.balloons.map { $0.id }
        XCTAssertEqual(ids.count, 3)
        let s = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles,
                           commands: [.setLayer(ids: ids, layer: .front)])
        XCTAssertTrue(s.balloons.allSatisfy { $0.layer == .front })
    }

    /// 命令要能编解码：`WorldCommand`走IPC（`balloonctl`）。
    func testSetLayerRoundTripsThroughCodable() throws {
        let command = WorldCommand.setLayer(ids: [1, 2, 3], layer: .behind)
        let data = try JSONEncoder().encode(command)
        let back = try JSONDecoder().decode(WorldCommand.self, from: data)
        guard case let .setLayer(ids, layer) = back else { return XCTFail("解码成了别的命令") }
        XCTAssertEqual(ids, [1, 2, 3])
        XCTAssertEqual(layer, .behind)
    }
}
