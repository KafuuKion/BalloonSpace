import Testing
import Foundation
@testable import BalloonCore

/// 「拥挤」退避判据的窗口覆盖面积口径（双屏轨2026-09-18 转来的发现：
/// 小主屏上这条判据几乎恒真，气球常态就待在退避层）。
///
/// 真因：`windowLayerCrowding()`原来把每个窗口裁剪到允许区域之后的面积**直接求和**，
/// 同一块被几个窗口叠着盖的区域被加了好几遍。桌面上的窗口天然层层重叠，
/// 求和一旦越过屏幕面积，`free`就被`min(covered, regionArea)`夹成0、拥挤度变成`.infinity`——
/// 与气球有多大、有几只完全无关，退避判据**恒真且永不解除**。
/// 改法：覆盖面积改用真并集（`PhysicsWorld.rectUnionArea`）。
@Suite final class WindowCrowdingUnionTests {
    /// 13.6 英寸 1:8 等效区域，与`CoveredScreenTests`、退避矩阵同口径。
    /// 需求方那台的主屏正是 1512×982 pt，映射过来就是这一块。
    private let board = BoardRect(x: 0, y: 0, width: 2.317, height: 1.506)
    private let dt = 1.0 / 60.0

    /// 屏幕点换算到米（1512 pt 对应 2.317 m）。
    private func pt(_ v: Double) -> Double { v * board.width / 1512.0 }

    private func rect(x: Double, y: Double, w: Double, h: Double) -> BoardRect {
        BoardRect(x: pt(x), y: pt(y), width: pt(w), height: pt(h))
    }

    private func window(_ id: Int, _ r: BoardRect) -> WindowObstacle {
        WindowObstacle(id: id, frame: r, previousFrame: r, velocity: .zero, layer: .normal, cornerRadius: 0.0012)
    }

    /// 改前的口径：裁剪后逐个求面积再相加。
    private func clippedSum(_ rects: [BoardRect], _ bounds: BoardRect) -> Double {
        var total = 0.0
        for r in rects {
            let x0 = max(r.minX, bounds.minX), x1 = min(r.maxX, bounds.maxX)
            let y0 = max(r.minY, bounds.minY), y1 = min(r.maxY, bounds.maxY)
            if x1 > x0 && y1 > y0 { total += (x1 - x0) * (y1 - y0) }
        }
        return total
    }

    /// 独立参照：把区域打成 1200×800 的格子数被盖到的格心。
    /// 与`rectUnionArea`的算法（坐标压缩加逐条归并）没有共用一行代码，用来互证。
    private func rasterUnion(_ rects: [BoardRect], _ bounds: BoardRect) -> Double {
        let nx = 1200, ny = 800
        let cw = bounds.width / Double(nx), ch = bounds.height / Double(ny)
        var hits = 0
        for i in 0..<nx {
            let cx = bounds.minX + (Double(i) + 0.5) * cw
            for j in 0..<ny {
                let cy = bounds.minY + (Double(j) + 0.5) * ch
                if rects.contains(where: { cx >= $0.minX && cx <= $0.maxX && cy >= $0.minY && cy <= $0.maxY }) {
                    hits += 1
                }
            }
        }
        return Double(hits) * cw * ch
    }

    // MARK: - 量化：求和对并集的倍数

    /// 三组「普通桌面」摆法下`covered`（求和）与真并集之比，以及它对拥挤度的后果。
    /// 这一条同时是量化，数字打在失败信息与`README`里。
    @Test func testOverlappingWindowsOverCountTheCoveredArea() {
        let cases: [(name: String, windows: [BoardRect])] = [
            // 两个半屏窗口左右各占 60%、中间叠 20%
            ("两窗叠 20%", [rect(x: 0, y: 0, w: 907, h: 982), rect(x: 605, y: 0, w: 907, h: 982)]),
            // 浏览器 + 编辑器 + 终端，三个都是大半屏并且互相压着（需求方那台的常态）
            ("三窗常态", [rect(x: 0, y: 100, w: 1100, h: 800),
                          rect(x: 300, y: 0, w: 1100, h: 850),
                          rect(x: 200, y: 200, w: 1000, h: 700)]),
            // 三个几乎重合的窗口（同一个 App 的多窗口）
            ("三窗近重合", [rect(x: 100, y: 100, w: 1000, h: 700),
                            rect(x: 120, y: 110, w: 1000, h: 700),
                            rect(x: 140, y: 120, w: 1000, h: 700)]),
        ]
        let area = board.width * board.height
        var lines: [String] = []
        for c in cases {
            let sum = clippedSum(c.windows, board)
            let union = PhysicsWorld.rectUnionArea(c.windows, clippedTo: board)
            let raster = rasterUnion(c.windows, board)
            #expect(abs(union - raster) <= area * 2e-3, "\(c.name)：并集与栅格参照对不上（\(union) vs \(raster)）")
            lines.append(String(format: "%@：求和 %.3f 屏、并集 %.3f 屏、倍数 %.2f，求和口径 free=%.4f 屏、并集口径 free=%.4f 屏",
                                c.name, sum / area, union / area, sum / union,
                                max(1 - min(sum / area, 1), 0), 1 - union / area))
            #expect(sum > union, "\(c.name)：重叠存在时求和必然大于并集")
        }
        // 三窗常态与三窗近重合都要越过「求和 ≥ 一整屏」，那正是拥挤度塌成无穷大的门槛
        for c in cases.dropFirst() {
            #expect((clippedSum(c.windows, board) / area) >= 1.0, "\(c.name)：求和应当越过一整屏（改前拥挤度在这里变 .infinity）")
            #expect((PhysicsWorld.rectUnionArea(c.windows, clippedTo: board) / area) < 0.85, "\(c.name)：真并集其实远没盖满")
        }
        print("窗口覆盖口径量化：\n" + lines.joined(separator: "\n"))
    }

    // MARK: - `rectUnionArea`本身

    /// 两个矩形的并集有闭式解，逐位对一遍。
    @Test func testTwoRectUnionMatchesClosedForm() {
        let a = rect(x: 0, y: 0, w: 800, h: 600)
        let b = rect(x: 400, y: 300, w: 800, h: 600)
        let overlap = pt(400) * pt(300)
        let expected = pt(800) * pt(600) * 2 - overlap
        #expect(abs(PhysicsWorld.rectUnionArea([a, b], clippedTo: board) - expected) <= 1e-9)
    }

    /// 完全重合的窗口只算一遍（改前算三遍）。
    @Test func testIdenticalWindowsCountOnce() {
        let a = rect(x: 100, y: 100, w: 900, h: 700)
        #expect(abs(PhysicsWorld.rectUnionArea([a, a, a], clippedTo: board) - (a.width * a.height)) <= 1e-9)
    }

    /// 不相交时并集等于求和——这一条保证单窗口与互不重叠的既有用例逐位不变
    /// （`CoveredScreenTests`全部是单窗口，退避矩阵里也只有单窗口场景）。
    @Test func testDisjointWindowsEqualTheOldSum() {
        let rects = [rect(x: 0, y: 0, w: 400, h: 400),
                     rect(x: 500, y: 0, w: 400, h: 400),
                     rect(x: 0, y: 500, w: 400, h: 400)]
        #expect(abs(PhysicsWorld.rectUnionArea(rects, clippedTo: board) - clippedSum(rects, board)) <= 1e-9)
        let one = [rect(x: 200, y: 200, w: 900, h: 500)]
        #expect(abs(PhysicsWorld.rectUnionArea(one, clippedTo: board) - clippedSum(one, board)) <= 1e-9)
    }

    /// 裁剪：区域外的部分不计，整块在区域外的窗口不计。
    @Test func testClippingDropsWhatIsOutsideTheRegion() {
        let half = BoardRect(x: 0, y: 0, width: board.width / 2, height: board.height)
        let spanning = BoardRect(x: 0, y: 0, width: board.width, height: board.height)
        #expect(abs(PhysicsWorld.rectUnionArea([spanning], clippedTo: half) - (half.width * half.height)) <= 1e-9)
        let outside = BoardRect(x: board.width + 1, y: 0, width: 0.5, height: 0.5)
        #expect(abs(PhysicsWorld.rectUnionArea([outside], clippedTo: half) - 0) <= 1e-12)
        #expect(abs(PhysicsWorld.rectUnionArea([], clippedTo: half) - 0) <= 1e-12)
    }

    /// 随机一批矩形与栅格参照互证，防止坐标压缩写错边界。
    @Test func testRandomRectsMatchRasterReference() {
        var rng = RandomSource(seed: 4131)
        for trial in 0..<8 {
            var rects: [BoardRect] = []
            for _ in 0..<6 {
                let x = rng.nextDouble(in: 0...board.width)
                let y = rng.nextDouble(in: 0...board.height)
                let w = rng.nextDouble(in: 0.05...board.width * 0.6)
                let h = rng.nextDouble(in: 0.05...board.height * 0.6)
                rects.append(BoardRect(x: x, y: y, width: w, height: h))
            }
            let union = PhysicsWorld.rectUnionArea(rects, clippedTo: board)
            let raster = rasterUnion(rects.map {
                BoardRect(x: max($0.minX, board.minX), y: max($0.minY, board.minY),
                          width: min($0.maxX, board.maxX) - max($0.minX, board.minX),
                          height: min($0.maxY, board.maxY) - max($0.minY, board.minY))
            }.filter { $0.width > 0 && $0.height > 0 }, board)
            #expect(abs(union - raster) <= board.width * board.height * 3e-3, "第\(trial)组随机矩形对不上栅格参照")
        }
    }

    // MARK: - 端到端：常态桌面下不该整层退避

    /// 三个互相压着的大窗口（求和越过一整屏、并集只有六成半）下，
    /// 拥挤判据不该成立，气球不该被赶到退避层。
    /// 改前：`covered`求和被夹到整屏、`free == 0`、`windowLayerCrowding()`返回`.infinity`，
    /// 于是**每一只**气球每一帧都满足拥挤判据，永远待在后层（需求方看到的「窗口对气球不起作用」）。
    @Test func testOrdinaryOverlappingDesktopDoesNotCrowdEveryBalloonAway() throws {
        var settings = PhysicsSettings()
        settings.maxBalloonCount = 12
        settings.skinLeakEnabled = false
        settings.nozzleLeakEnabled = false
        let world = PhysicsWorld(settings: settings, rng: RandomSource(seed: 20260918))
        let windows = [window(1, rect(x: 0, y: 100, w: 1100, h: 800)),
                       window(2, rect(x: 300, y: 0, w: 1100, h: 850)),
                       window(3, rect(x: 200, y: 200, w: 1000, h: 700))]
        let obstacles = ObstacleSnapshot(timestamp: 1, displays: [DisplayRegion(id: 1, frame: board)],
                                         windows: windows)
        var snap = try world.step(realElapsed: dt, obstacles: obstacles,
                              commands: [.addBalloon(shape: .round, color: .ice, count: 3)])
        for _ in 0..<300 { snap = try world.step(realElapsed: dt, obstacles: obstacles, commands: []) }

        let crowding = world.windowLayerCrowding()
        let sum = clippedSum(windows.map { $0.frame }, board)
        let union = PhysicsWorld.rectUnionArea(windows.map { $0.frame }, clippedTo: board)
        let area = board.width * board.height
        print(String(format: "三窗常态端到端：求和 %.3f 屏（改前 covered，被夹到 1 屏 → free=0 → 拥挤度 .infinity）、"
                     + "并集 %.3f 屏 → free=%.3f 屏 → 拥挤度 %.4f",
                     sum / area, union / area, 1 - union / area, crowding))
        #expect(crowding.isFinite, "拥挤度不该是无穷大（改前正是 .infinity）")
        #expect(crowding <= 1.0, "常态重叠桌面下拥挤判据不该成立（实测 \(crowding)）")
        let crowdedOut = snap.balloons.filter { b in
            world.retreatState(of: b.id)?.isCrowded == true
        }
        #expect(crowdedOut.isEmpty, "不该有球因「拥挤」退避（实测 \(crowdedOut.count) 只）")
    }

    /// 反向守门：窗口**真的**把屏幕铺满时，每只气球都得离开普通层并一直待在外面。
    /// 换成并集口径之后最怕的是「再也退不走」，这一条钉住那一头。
    ///
    /// 现行需求：窗口层没有空闲面积时气球退避（需求方2026-09-16 拥挤退避）、Q64「完全覆盖也退」、
    /// 用户 2026-10-30「被覆盖就直接触发退避」。（2026-12-05 改判据：原用例断言
    /// `windowLayerCrowding() > 1`，那是诊断数值——被盖满的球按「遮盖」退避，不计入拥挤度，
    /// 于是它为 0，而用户可见的要求已经满足。按 11-27「测试把诊断数值误当目标须改判据」改为断言层级。）
    @Test func testTrulyFullScreenMovesEveryBalloonOutOfTheNormalLayer() throws {
        var settings = PhysicsSettings()
        settings.maxBalloonCount = 12
        let world = PhysicsWorld(settings: settings, rng: RandomSource(seed: 7))
        // 四块拼满整屏，互不重叠：并集就是一整屏
        let windows = [window(1, BoardRect(x: 0, y: 0, width: board.width / 2, height: board.height / 2)),
                       window(2, BoardRect(x: board.width / 2, y: 0,
                                           width: board.width / 2, height: board.height / 2)),
                       window(3, BoardRect(x: 0, y: board.height / 2,
                                           width: board.width / 2, height: board.height / 2)),
                       window(4, BoardRect(x: board.width / 2, y: board.height / 2,
                                           width: board.width / 2, height: board.height / 2))]
        let obstacles = ObstacleSnapshot(timestamp: 1, displays: [DisplayRegion(id: 1, frame: board)],
                                         windows: windows)
        #expect(abs(PhysicsWorld.rectUnionArea(windows.map { $0.frame }, clippedTo: board) - (board.width * board.height)) <= 1e-9)
        var snap = try world.step(realElapsed: dt, obstacles: obstacles,
                                  commands: [.addBalloon(shape: .round, color: .ice, count: 3)])
        var guardCount = 0
        while snap.balloons.count < 3 && guardCount < 8 {
            #expect(snap.balloons.allSatisfy { $0.layer != .normal }, "出生中就有球留在普通层：\(snap.balloons.map(\.layer))")
            snap = try world.step(realElapsed: dt, obstacles: obstacles, commands: [])
            guardCount += 1
        }
        try #require(snap.balloons.count == 3, "三只没有全部出生（\(snap.balloons.count)）")
        print("[crowding] full screen: layers \(snap.balloons.map(\.layer)), crowding \(world.windowLayerCrowding())")
        for f in 0...120 {
            if f > 0 { snap = try world.step(realElapsed: dt, obstacles: obstacles, commands: []) }
            let inNormal = snap.balloons.filter { $0.layer == .normal }
            #expect(inNormal.isEmpty, "铺满整屏的第 \(f) 帧仍有 \(inNormal.count) 只在普通层")
            if !inNormal.isEmpty { break }
        }
    }
}
