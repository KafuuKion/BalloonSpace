import XCTest
@testable import BalloonCore

/// 贴着屏幕边缘抓住一瓣往另一瓣掰，不许掰出真交错（需求方 2026-09-18 的优先缺陷）。
///
/// 决策196 修掉的是**出生**时被窗口压穿那一路；这一条是**运行期抓取**那一路，入口完全不同：
/// 气球静止贴在允许区域一侧的墙上，墙吃掉平移，抓取弹簧的跟随误差一路涨到力上限
/// （`grabMaxForce` 2 N 满额），于是一个子步里两瓣之间的间距从 14.3 mm 直接合到 0。
///
/// **判据**与 `PhysicsWorld.hasTrueSelfIntersection`、`scripts/dev/notes_fold_main.swift`、
/// `scripts/dev/notes_spawn_main.swift` 的 `bodyCrossings` 同一口径：环距 > 3、排除气嘴区的真相交边对数。
/// 标准态整条轮廓是简单多边形（自由空间对照全程 0），所以任何非 0 都是真交错。
///
/// **门限**取自隔离快照的扫描（光标 0.3 到 1.5 m/s × 位移 100 到 300 mm，
/// 见 `data/investigations/notes-drag-intersection/README.md`）：幅度是主变量，
/// 100 mm 任何速度都干净，150 mm 起开始交错，200 mm 起各档速度全部交错。
/// 这里钉住门限之上的三个点，外加一个自由空间对照（决策145 说正常拖拽下干净）。
///
/// **改前红／改后绿的复现方式**：环境变量 `BALLOON_FOLD_DISABLE_FIX=1` 把
/// `ContactSolver.selfCCDEnabled` 与 `ContactSolver.grabPenetrationFade` 关掉，
/// 就回到 2026-09-18 之前的行为，本组用例随即变红。
final class FoldThroughTests: XCTestCase {

    private static let fixDisabled = ProcessInfo.processInfo.environment["BALLOON_FOLD_DISABLE_FIX"] == "1"

    override func setUp() {
        super.setUp()
        ContactSolver.selfCCDEnabled = !FoldThroughTests.fixDisabled
        ContactSolver.grabPenetrationFade = !FoldThroughTests.fixDisabled
    }

    override func tearDown() {
        ContactSolver.selfCCDEnabled = true
        ContactSolver.grabPenetrationFade = true
        super.tearDown()
    }

    private func loadAsset(_ shape: String) throws -> BalloonMeshAsset {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Resources/meshes/\(shape).balloonmesh")
        return try BalloonMeshAsset.load(try Data(contentsOf: url))
    }

    /// 真自交边对数（环距 > 3、排除气嘴区）。
    private func crossings(_ b: SoftBalloon) -> Int {
        var n = 0
        let count = b.vertexCount
        for i in 0..<count {
            let ri = b.regionOfVertex[i]
            if ri >= 0 && b.regions[ri].name == "nozzle" { continue }
            let a1 = b.positions[i], a2 = b.positions[b.nextVertex[i]]
            var j = i + 3
            while j < count {
                let d = abs(i - j)
                if Swift.min(d, count - d) > 3 {
                    let rj = b.regionOfVertex[j]
                    if !(rj >= 0 && b.regions[rj].name == "nozzle"),
                       PolygonMath.segmentsIntersect(a1, a2, b.positions[j], b.positions[b.nextVertex[j]]) {
                        n += 1
                    }
                }
                j += 1
            }
        }
        return n
    }

    /// 一次「贴墙掰折」：返回(首次交错帧或 -1, 峰值对数, 末帧对数)。
    /// `wall` 为 nil 时气球摆在屏幕正中（自由空间对照）。
    private func fold(asset: BalloonMeshAsset, wallLeft: Bool,
                      speed: Double, amplitude: Double) throws -> (first: Int, peak: Int, last: Int) {
        var settings = PhysicsSettings()
        settings.skinLeakEnabled = false
        settings.nozzleLeakEnabled = false
        settings.gravity = 0
        let display = DisplayRegion(id: 1, frame: BoardRect(x: 0, y: 0, width: 2.317, height: 1.506))
        let world = PhysicsWorld(settings: settings, rng: RandomSource(seed: 7))
        let obstacles = ObstacleSnapshot(timestamp: 0, displays: [display], windows: [])
        let dt = 1.0 / 60.0
        var snap = try world.step(realElapsed: dt, obstacles: obstacles,
                              commands: [.registerMesh(asset), .addBalloon(shape: .notes, color: .ice, count: 1)])
        while snap.balloons.isEmpty { snap = try world.step(realElapsed: dt, obstacles: obstacles, commands: []) }
        let id = snap.balloons.last!.id
        guard let body = world.body(of: id) else { return (-1, 0, 0) }
        var center = display.frame.center
        if wallLeft { center.x = display.frame.minX + body.boundingBox.width / 2 }
        try world.translate(id: id, by: center - body.centroid)
        world.setVelocity(of: id, .zero)
        for _ in 0..<120 { _ = try world.step(realElapsed: dt, obstacles: obstacles, commands: []) }
        guard let b0 = world.body(of: id) else { return (-1, 0, 0) }

        // notes 的两个音符头顶点区间（`Resources/meshes/notes.balloonmesh` 标准几何实测，
        // 与 scripts/dev/notes_spawn_main.swift、notes_fold_main.swift 同一套写死编号）
        func headCenter(_ range: ClosedRange<Int>) -> Vector2 {
            var c = Vector2.zero
            for i in range { c += b0.positions[i] }
            return c * (1.0 / Double(range.count))
        }
        let leftHead = headCenter(77...91), rightHead = headCenter(27...41)
        // 靠墙那一瓣＝x 较小的那个头；抓住**离墙远**的那一瓣，往靠墙那一瓣推：
        // 墙提供反作用力，抓取弹簧的位移于是全部变成折叠而不是平移。
        let leftIsNear = leftHead.x <= rightHead.x
        let nearC = leftIsNear ? leftHead : rightHead
        let farRange = leftIsNear ? 27...41 : 77...91
        var grabV = farRange.lowerBound
        for i in farRange where b0.positions[i].distance(to: nearC) > b0.positions[grabV].distance(to: nearC) {
            grabV = i
        }
        let grabPoint = b0.positions[grabV]
        let dir = (nearC - grabPoint).normalized(or: Vector2(x: 1, y: 0))
        _ = try world.step(realElapsed: dt, obstacles: obstacles, commands: [.grabBegin(id: id, worldPoint: grabPoint)])

        let pushFrames = Swift.max(Int((amplitude / speed) * 60.0), 1)
        var target = grabPoint
        var first = -1, peak = 0, last = 0
        for frame in 0..<(pushFrames + 60) {
            if frame < pushFrames { target = target + dir * (speed * dt) }
            _ = try world.step(realElapsed: dt, obstacles: obstacles, commands: [.grabMove(worldPoint: target)])
            guard let b = world.body(of: id) else { break }
            let n = crossings(b)
            if n > 0 && first < 0 { first = frame }
            peak = Swift.max(peak, n)
            last = n
        }
        _ = try world.step(realElapsed: dt, obstacles: obstacles, commands: [.grabEnd])
        return (first, peak, last)
    }

    /// 门限之上的三个点：贴墙掰折全程不许出现真交错。
    func testWallFoldDoesNotSelfIntersect() throws {
        let asset = try loadAsset("notes")
        let points: [(Double, Double)] = [(0.30, 0.15), (1.00, 0.20), (1.50, 0.30)]
        var rows: [(Double, Double, Int, Int, Int)] = []
        for (speed, amp) in points {
            let r = try fold(asset: asset, wallLeft: true, speed: speed, amplitude: amp)
            rows.append((speed, amp, r.first, r.peak, r.last))
        }
        print("| 光标 m/s | 幅度 mm | 首交错帧 | 峰对数 | 末帧对数 |")
        print("|---|---|---|---|---|")
        for r in rows {
            print(String(format: "| %.2f | %.0f | %@ | %d | %d |", r.0, r.1 * 1000,
                         r.2 < 0 ? "从不" : "\(r.2)", r.3, r.4))
        }
        for r in rows {
            XCTAssertEqual(r.3, 0,
                           String(format: "光标%.2f m/s × %.0f mm 贴墙掰折掰出了%d对真交错（首次第%d帧）",
                                  r.0, r.1 * 1000, r.3, r.2))
        }
    }

    /// 自由空间对照：决策145 早就判过正常拖拽下干净，这一条钉住它不许因为本次改动变脏。
    func testFreeSpaceFoldStaysClean() throws {
        let asset = try loadAsset("notes")
        let r = try fold(asset: asset, wallLeft: false, speed: 1.0, amplitude: 0.20)
        print(String(format: "自由空间 1.00 m/s × 200 mm：首交错%@ 峰%d对 末%d对",
                     r.first < 0 ? "从不" : "第\(r.first)帧", r.peak, r.last))
        XCTAssertEqual(r.peak, 0, "自由空间掰折出现了\(r.peak)对真交错")
    }
}
