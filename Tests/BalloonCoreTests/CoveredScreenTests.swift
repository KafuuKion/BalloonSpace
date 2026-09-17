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
        // **不要在这里加绝对上限**：96%覆盖下屏幕只剩约23 mm的边条，而一只round标准球宽281 mm，
        // 任何位置都必然压住九成以上的包围盒——那是几何决定的，不是兜底没做好。
        // 实测兜底给出0.904、均匀随机最差接近1.0。这条用例要钉的是「比均匀随机好」，
        // 加绝对上限只会得到一个几何上不可能满足的判据（本轮就是这么失败的）。
        XCTAssertLessThan(overlap, 0.98, "也不该是完全埋进去（那说明兜底压根没跑）")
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

    /// **窗口要能把气球压扁，而不是一碰就把它退避走**（决策169，需求方2026-09-17实机报告
    /// 「开启后方退避时，窗口完全和气球没有任何互动了」）。
    ///
    /// 这是决策164 那条「被压扁」判据引入的回归：驻留期只有0.6秒、门限只有28%，
    /// 于是一个窗口扫过去就足以把球退避到后方层，而后方层不与窗口碰撞、又回不来，
    /// 于是「再也没有互动」。日常覆盖率下**一只都不该退避**。
    func testOrdinaryWindowCoverageSquashesButDoesNotRetreat() {
        for coverage in [0.5, 0.8] {
            var settings = PhysicsSettings()
            settings.maxBalloonCount = 24
            let world = PhysicsWorld(settings: settings, rng: RandomSource(seed: 9))
            let obstacles = ObstacleSnapshot(timestamp: 1, displays: [DisplayRegion(id: 1, frame: board)],
                                             windows: [centredWindow(coverage: coverage)])
            var snap = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles,
                                  commands: [.addBalloon(shape: .round, color: .ice, count: 20)])
            for _ in 0..<360 { snap = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: []) }
            let retreated = snap.balloons.filter { $0.layer != .normal }
            XCTAssertTrue(retreated.isEmpty,
                          "覆盖\(coverage)属于日常情形，不该有球退避（实测退避\(retreated.count)只）")
            // 而且它们确实被压到了：这正是需求方要看的互动
            let worst = snap.balloons.compactMap { world.body(of: $0.id)?.standardAreaDeficit() }.max() ?? 0
            if coverage >= 0.8 {
                XCTAssertGreaterThan(worst, 0.05, "覆盖0.8下应当看得出被压扁（实测最大亏空\(worst)）")
            }
        }
    }

    /// 极端覆盖（96%，屏幕只剩几十毫米的边条）下仍然要退避，否则球会被永久对夹成一半面积。
    func testExtremeCoverageStillRetreats() {
        var settings = PhysicsSettings()
        settings.maxBalloonCount = 24
        let world = PhysicsWorld(settings: settings, rng: RandomSource(seed: 9))
        let obstacles = ObstacleSnapshot(timestamp: 1, displays: [DisplayRegion(id: 1, frame: board)],
                                         windows: [centredWindow(coverage: 0.96)])
        var snap = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles,
                              commands: [.addBalloon(shape: .round, color: .ice, count: 20)])
        for _ in 0..<600 { snap = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: []) }
        XCTAssertTrue(snap.balloons.allSatisfy { $0.layer != .normal }, "96%覆盖下应当全部退避")
        for b in snap.balloons {
            let body = try! XCTUnwrap(world.body(of: b.id))
            XCTAssertLessThan(body.standardAreaDeficit(), 0.2, "退避之后面积应当恢复")
        }
    }

    /// 退避之后不能来回抖。
    func testCrushedRetreatDoesNotOscillate() {
        var settings = PhysicsSettings()
        settings.maxBalloonCount = 24
        let world = PhysicsWorld(settings: settings, rng: RandomSource(seed: 9))
        let obstacles = ObstacleSnapshot(timestamp: 1, displays: [DisplayRegion(id: 1, frame: board)],
                                         windows: [centredWindow(coverage: 0.96)])
        var snap = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles,
                              commands: [.addBalloon(shape: .round, color: .ice, count: 20)])
        var previousLayer: [BalloonID: BalloonLayer] = [:]
        var flips = 0
        for _ in 0..<600 {
            snap = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: [])
            for b in snap.balloons {
                if let p = previousLayer[b.id], p != b.layer { flips += 1 }
                previousLayer[b.id] = b.layer
            }
        }
        XCTAssertLessThanOrEqual(flips, 40, "10秒里一共换了\(flips)次层，说明在两层之间来回抖")
    }

    /// 撤走窗口之后要能回到普通层，**而且不能瞬移**。
    ///
    /// 「不能瞬移」是需求方2026-09-17报的第二条：「移开窗口，气球会瞬间拉扯到整个屏幕高度
    /// 然后瞬移到另一边」。成因是回到普通层那一刻球还埋在窗口里，而普通层与窗口碰撞，
    /// 接触求解在一帧里把整个穿透推平。**限速拦不住它**（那是位置修正不是速度，同决策147）。
    func testCrushedBalloonComesBackWithoutTeleporting() {
        var settings = PhysicsSettings()
        settings.maxBalloonCount = 24
        let world = PhysicsWorld(settings: settings, rng: RandomSource(seed: 9))
        let covered = ObstacleSnapshot(timestamp: 1, displays: [DisplayRegion(id: 1, frame: board)],
                                       windows: [centredWindow(coverage: 0.96)])
        var snap = world.step(realElapsed: 1.0 / 60.0, obstacles: covered,
                              commands: [.addBalloon(shape: .round, color: .ice, count: 12)])
        for _ in 0..<600 { snap = world.step(realElapsed: 1.0 / 60.0, obstacles: covered, commands: []) }
        XCTAssertTrue(snap.balloons.allSatisfy { $0.layer != .normal }, "先要都退避掉")

        let clear = ObstacleSnapshot(timestamp: 20, displays: [DisplayRegion(id: 1, frame: board)], windows: [])
        var previous: [BalloonID: SIMD2<Float>] = [:]
        for b in snap.balloons { previous[b.id] = b.centroid }
        var worstStep = 0.0
        for _ in 0..<600 {
            snap = world.step(realElapsed: 1.0 / 60.0, obstacles: clear, commands: [])
            for b in snap.balloons {
                if let p = previous[b.id] {
                    let dx = Double(b.centroid.x - p.x), dy = Double(b.centroid.y - p.y)
                    worstStep = Swift.max(worstStep, (dx * dx + dy * dy).squareRoot())
                }
                previous[b.id] = b.centroid
            }
        }
        let back = snap.balloons.filter { $0.layer == .normal }.count
        XCTAssertGreaterThan(back, snap.balloons.count / 2, "窗口撤走后大部分球该回到普通层（只回来\(back)只）")
        XCTAssertLessThan(worstStep, 0.12, "回来的过程中单帧质心位移\(worstStep * 1000) mm，是瞬移")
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
