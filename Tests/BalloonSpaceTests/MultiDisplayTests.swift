import XCTest
import AppKit
import BalloonCore
@testable import BalloonSpace

/// 多显示器路径的离屏复现（决策137的后续：「关掉『仅在主显示器上运行』后气球全消失」根因未定位）。
///
/// 本机只有一块屏，`DisplayRebuildTests`只能覆盖单屏的切换与反复重建。这里改为**构造**`ScreenProbe`
/// 数组（两屏左右相邻、上下相邻、分辨率不同、主屏在右的负坐标、对角相邻），用
/// `DisplayManager.select` / `pointsPerMeter` / `regions`（产品代码本身）算出允许区域与覆盖表面，
/// 再把区域喂给真正的`PhysicsWorld`跑若干帧，逐条检查两个致命判据：
///
/// 1. 气球质心落到**所有**允许区域之外；
/// 2. 表面数为0而气球数不为0（或气球归属退回到别块屏幕的表面，那等于画到屏幕外）。
final class MultiDisplayTests: XCTestCase {

    // MARK: - 布局

    struct Arrangement {
        var name: String
        var screens: [ScreenProbe]
    }

    /// 13.6英寸retina主屏：1512×982点、物理宽294 mm。AppKit里主屏frame原点恒为(0,0)。
    static let main13 = ScreenProbe(displayID: 1, frame: NSRect(x: 0, y: 0, width: 1512, height: 982),
                                    backingScaleFactor: 2, physicalWidthMillimeters: 294)

    static let arrangements: [Arrangement] = [
        Arrangement(name: "单屏", screens: [main13]),
        Arrangement(name: "两屏左右相邻（同高）", screens: [
            main13,
            ScreenProbe(displayID: 2, frame: NSRect(x: 1512, y: 0, width: 1512, height: 982),
                        backingScaleFactor: 2, physicalWidthMillimeters: 294)
        ]),
        Arrangement(name: "两屏上下相邻（同宽）", screens: [
            main13,
            ScreenProbe(displayID: 2, frame: NSRect(x: 0, y: 982, width: 1512, height: 982),
                        backingScaleFactor: 2, physicalWidthMillimeters: 294)
        ]),
        Arrangement(name: "两屏分辨率不同（副屏在右、更高）", screens: [
            main13,
            ScreenProbe(displayID: 2, frame: NSRect(x: 1512, y: -229, width: 2560, height: 1440),
                        backingScaleFactor: 1, physicalWidthMillimeters: 597)
        ]),
        Arrangement(name: "主屏在右、副屏负坐标（同高）", screens: [
            main13,
            ScreenProbe(displayID: 2, frame: NSRect(x: -1920, y: 0, width: 1920, height: 982),
                        backingScaleFactor: 1, physicalWidthMillimeters: 527)
        ]),
        Arrangement(name: "主屏在右、副屏负坐标且更高", screens: [
            main13,
            ScreenProbe(displayID: 2, frame: NSRect(x: -2560, y: -229, width: 2560, height: 1440),
                        backingScaleFactor: 1, physicalWidthMillimeters: 597)
        ]),
        Arrangement(name: "两屏对角相邻（只在角上接触）", screens: [
            main13,
            ScreenProbe(displayID: 2, frame: NSRect(x: 1512, y: 982, width: 1512, height: 982),
                        backingScaleFactor: 2, physicalWidthMillimeters: 294)
        ])
    ]

    /// 跑世界的那几条是重活（debug下七种布局×五种模式要十几分钟），默认只跑**能复现问题的三种布局**，
    /// 全矩阵要显式打开：`BALLOON_MULTIDISPLAY=full swift test -c release -Xswiftc -enable-testing --filter MultiDisplayTests`。
    /// 纯函数那几条（区域换算、归属判定、异常判据、报告）与布局数无关，一律全跑。
    static let runsFullMatrix = ProcessInfo.processInfo.environment["BALLOON_MULTIDISPLAY"] == "full"

    /// 跑世界时用的布局：默认是单屏（对照）加两种「外接矩形有死区」的，全矩阵时是七种。
    static var worldArrangements: [Arrangement] {
        guard !runsFullMatrix else { return arrangements }
        let wanted = ["单屏", "两屏分辨率不同（副屏在右、更高）", "两屏对角相邻（只在角上接触）"]
        return arrangements.filter { wanted.contains($0.name) }
    }

    /// 帧数缩放：默认按三分之一跑，全矩阵时足量。
    static func frames(_ n: Int) -> Int { runsFullMatrix ? n : max(n / 3, 40) }
    static func balloons(_ n: Int) -> Int { runsFullMatrix ? n : max(n / 2, 2) }

    // MARK: - 组装（走产品代码）

    struct Setup {
        var selected: [ScreenProbe]
        var regions: [DisplayRegion]
        var surfaces: [SurfaceProbe]
        var pointsPerMeter: Double
    }

    func setUpDisplays(_ a: Arrangement, mainOnly: Bool, mode: BoundaryMode,
                       selectedIDs: [Int] = [], displayScale: Double = 1.0 / 8.0) -> Setup {
        let mainID = a.screens.first { $0.isMain }?.displayID ?? a.screens[0].displayID
        let mainProbe = a.screens.first { $0.displayID == mainID } ?? a.screens[0]
        let scale = DisplayManager.pointsPerMeter(main: mainProbe, displayScale: displayScale)
        let selected = DisplayManager.select(screens: a.screens, mainOnly: mainOnly, mode: mode,
                                             selectedDisplayIDs: selectedIDs, mainDisplayID: mainID)
        let regions = DisplayManager.regions(screens: selected, pointsPerMeter: scale.value)
        // `LayerManager.rebuild`的行为：每块参与的显示器建三张表面，screenFrame就是屏幕矩形
        let surfaces = selected.flatMap { s in
            BalloonLayer.allCases.map {
                SurfaceProbe(displayID: s.displayID, layer: $0, screenFrame: s.frame,
                             contentsScale: s.backingScaleFactor)
            }
        }
        return Setup(selected: selected, regions: regions, surfaces: surfaces, pointsPerMeter: scale.value)
    }

    // MARK: - 世界

    func makeWorld(mode: BoundaryMode, maxCount: Int, seed: UInt64 = 7) -> PhysicsWorld {
        var s = PhysicsSettings()
        s.maxBalloonCount = maxCount
        s.boundaryMode = mode
        return PhysicsWorld(settings: s, rng: RandomSource(seed: seed))
    }

    @discardableResult
    func step(_ world: PhysicsWorld, regions: [DisplayRegion], frames: Int,
              commands: [WorldCommand] = []) throws -> WorldSnapshot {
        let obstacles = ObstacleSnapshot(timestamp: 1, displays: regions, windows: [])
        var snap = try world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: commands)
        for _ in 1..<max(frames, 1) {
            snap = try world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: [])
        }
        return snap
    }

    // MARK: - 判据

    struct Verdict {
        /// 质心落在所有允许区域之外。`wideArea`按算法设计5.6允许（屏外顶点不绘制），其余四种模式是缺陷。
        var outsideAllRegions: [Int] = []
        /// 归属退回（质心不在任何同层级表面里）。
        var fallbackSurface: [Int] = []
        /// 退回时选的**不是最近**的那张表面：那才是「画到别块屏幕、屏幕上整只消失」。任何模式下都不可接受。
        var fallbackNotNearest: [Int] = []
        var withoutSurface: [Int] = []
        var nonFinite: [Int] = []
        var worstDistanceMeters: Double = 0

        var isClean: Bool {
            outsideAllRegions.isEmpty && fallbackSurface.isEmpty && withoutSurface.isEmpty && nonFinite.isEmpty
        }
        /// `wideArea`下「在区域外并退回最近表面」是设计允许的，其余问题一律不接受。
        func isAcceptable(mode: BoundaryMode) -> Bool {
            if !fallbackNotNearest.isEmpty || !withoutSurface.isEmpty || !nonFinite.isEmpty { return false }
            if mode == .wideArea { return true }
            return isClean
        }
        var summary: String {
            if isClean { return "干净" }
            var parts: [String] = []
            if !outsideAllRegions.isEmpty {
                parts.append(String(format: "区域外%d只（最远%.3f m）", outsideAllRegions.count, worstDistanceMeters))
            }
            if !fallbackSurface.isEmpty { parts.append("表面退回\(fallbackSurface.count)只") }
            if !fallbackNotNearest.isEmpty { parts.append("退回到非最近表面\(fallbackNotNearest.count)只") }
            if !withoutSurface.isEmpty { parts.append("无表面\(withoutSurface.count)只") }
            if !nonFinite.isEmpty { parts.append("坐标非有限\(nonFinite.count)只") }
            return parts.joined(separator: "，")
        }
    }

    /// 同层级表面里离这个点最近的那张（用来核对退回分支选得对不对）。
    private func nearestSurfaceIndex(_ p: NSPoint, layer: BalloonLayer, surfaces: [SurfaceProbe]) -> Int? {
        var best: Int?
        var bestDistance = Double.infinity
        for (i, s) in surfaces.enumerated() where s.layer == layer {
            let r = s.screenFrame
            let dx = max(Double(r.minX - p.x), 0, Double(p.x - r.maxX))
            let dy = max(Double(r.minY - p.y), 0, Double(p.y - r.maxY))
            let d = dx * dx + dy * dy
            if d < bestDistance { bestDistance = d; best = i }
        }
        return best
    }

    func judge(_ snap: WorldSnapshot, setup: Setup) -> Verdict {
        var v = Verdict()
        for b in snap.balloons {
            let c = Vector2(x: Double(b.centroid.x), y: Double(b.centroid.y))
            guard c.x.isFinite, c.y.isFinite else { v.nonFinite.append(b.id); continue }
            if !setup.regions.contains(where: { $0.frame.contains(c) }) {
                v.outsideAllRegions.append(b.id)
                var best = Double.infinity
                for r in setup.regions {
                    let dx = max(r.frame.minX - c.x, 0, c.x - r.frame.maxX)
                    let dy = max(r.frame.minY - c.y, 0, c.y - r.frame.maxY)
                    best = min(best, (dx * dx + dy * dy).squareRoot())
                }
                v.worstDistanceMeters = max(v.worstDistanceMeters, best)
            }
            let points = NSPoint(x: c.x * setup.pointsPerMeter, y: c.y * setup.pointsPerMeter)
            let pick = DisplayDiagnostics.surfaceIndex(centerPoints: points, layer: b.layer,
                                                       surfaces: setup.surfaces)
            if pick.index == nil { v.withoutSurface.append(b.id) }
            else if pick.usedFallback {
                v.fallbackSurface.append(b.id)
                if pick.index != nearestSurfaceIndex(points, layer: b.layer, surfaces: setup.surfaces) {
                    v.fallbackNotNearest.append(b.id)
                }
            }
        }
        return v
    }

    // MARK: - 1. 区域与表面的组装本身

    /// 每块参与的显示器都要有三张表面，区域与屏幕矩形只差一个`pointsPerMeter`，
    /// 且负坐标（主屏在右时副屏的x是负的）不会被当成0或被丢掉。
    func testRegionsAndSurfacesMatchScreensInEveryArrangement() {
        for a in MultiDisplayTests.arrangements {
            for mode in BoundaryMode.allCases {
                let s = setUpDisplays(a, mainOnly: false, mode: mode)
                XCTAssertEqual(s.selected.count, a.screens.count, "\(a.name)／\(mode.rawValue)：参与的屏幕数")
                XCTAssertEqual(s.regions.count, a.screens.count, "\(a.name)／\(mode.rawValue)：区域数")
                XCTAssertEqual(s.surfaces.count, a.screens.count * BalloonLayer.allCases.count,
                               "\(a.name)／\(mode.rawValue)：表面数")
                for screen in a.screens {
                    guard let region = s.regions.first(where: { $0.id == screen.displayID }) else {
                        XCTFail("\(a.name)／\(mode.rawValue)：显示器\(screen.displayID)没有对应的允许区域")
                        continue
                    }
                    XCTAssertEqual(region.frame.minX, Double(screen.frame.minX) / s.pointsPerMeter, accuracy: 1e-9,
                                   "\(a.name)：显示器\(screen.displayID)的minX（负坐标不能被吃掉）")
                    XCTAssertEqual(region.frame.minY, Double(screen.frame.minY) / s.pointsPerMeter, accuracy: 1e-9)
                    XCTAssertEqual(region.frame.width, Double(screen.frame.width) / s.pointsPerMeter, accuracy: 1e-9)
                    XCTAssertEqual(s.surfaces.filter { $0.displayID == screen.displayID }.count, 3)
                }
            }
        }
    }

    /// §4「显示器断开时释放该屏的表面」（决策184排期批二）：`AppDelegate.screensChanged()`在
    /// `NSScreen.screens.isEmpty`时显式调用`layers.teardown()`，但即使不加那条显式分支，
    /// `layers.rebuild(displays:)`本来就会因为`DisplayManager.select`对零块屏幕老实返回空
    /// 而建出零表面——这里钉住这一层最底下的纯函数行为，不需要真的拔掉显示器。
    func testSelectWithNoScreensReturnsEmptyRegardlessOfMode() {
        for mode in BoundaryMode.allCases {
            let selected = DisplayManager.select(screens: [], mainOnly: false, mode: mode,
                                                 selectedDisplayIDs: [], mainDisplayID: 1)
            XCTAssertTrue(selected.isEmpty, "\(mode.rawValue)：零块屏幕时不该选出任何屏幕")
        }
        let mainOnlySelected = DisplayManager.select(screens: [], mainOnly: true, mode: .hard,
                                                     selectedDisplayIDs: [], mainDisplayID: 1)
        XCTAssertTrue(mainOnlySelected.isEmpty, "「仅在主显示器上运行」开着但没有屏幕时同样该是空")
        XCTAssertTrue(DisplayManager.regions(screens: [], pointsPerMeter: 642.86).isEmpty)
    }

    /// 「仅在主显示器上运行」开着时只有主屏参与，关掉后全部参与；主屏在右（副屏负坐标）时
    /// 选出来的必须仍是原点在(0,0)那块，而不是`screens[0]`碰巧是谁。
    func testMainOnlySelectsTheOriginScreen() {
        for a in MultiDisplayTests.arrangements {
            let onlyMain = setUpDisplays(a, mainOnly: true, mode: .hard)
            XCTAssertEqual(onlyMain.selected.count, 1, a.name)
            XCTAssertEqual(onlyMain.selected[0].frame.origin, .zero, "\(a.name)：主屏的frame原点应当是(0,0)")
            XCTAssertEqual(onlyMain.regions.count, 1, a.name)
            XCTAssertEqual(onlyMain.regions[0].frame.minX, 0, accuracy: 1e-12)

            let all = setUpDisplays(a, mainOnly: false, mode: .hard)
            XCTAssertEqual(all.selected.count, a.screens.count, a.name)
        }
        // 「选定显示器」模式：选一块不存在的ID要退回主屏，而不是空区域（空区域等于「没有显示器」）
        let ghost = setUpDisplays(MultiDisplayTests.arrangements[1], mainOnly: false,
                                  mode: .selectedDisplays, selectedIDs: [999])
        XCTAssertEqual(ghost.selected.count, 1)
        XCTAssertEqual(ghost.selected[0].frame.origin, .zero)
    }

    // MARK: - 2. 外接矩形死区（出生位置用的是它）

    /// `PhysicsWorld.spawnPosition`在`allowedBounds`（各屏外接矩形）上随机，
    /// 而高度不一致的两屏、对角相邻的两屏，外接矩形里有大片不属于任何显示器的死区。
    /// 这一条把每种布局的死区占比打出来，并对「有死区」的布局断言出生点会落进去。
    func testBoundingBoxDeadZonePerArrangement() {
        print("\n== 各布局的外接矩形死区 ==")
        print("布局\t区域面积（m²）\t死区面积（m²）\t死区占比")
        for a in MultiDisplayTests.arrangements {
            let s = setUpDisplays(a, mainOnly: false, mode: .hard)
            let total = s.regions.reduce(0.0) { $0 + $1.frame.width * $1.frame.height }
            let dead = DisplayDiagnostics.deadZoneArea(regions: s.regions)
            print(String(format: "%@\t%.4f\t%.4f\t%.1f%%", a.name, total, dead,
                         total > 0 ? dead / total * 100 : 0))
        }
        // 同高左右相邻、同宽上下相邻、单屏：外接矩形恰好等于并集，没有死区
        for name in ["单屏", "两屏左右相邻（同高）", "两屏上下相邻（同宽）"] {
            let a = MultiDisplayTests.arrangements.first { $0.name == name }!
            let s = setUpDisplays(a, mainOnly: false, mode: .hard)
            XCTAssertEqual(DisplayDiagnostics.deadZoneArea(regions: s.regions), 0, accuracy: 1e-9, name)
        }
        // 高度不一致与对角相邻：必然有死区
        for name in ["两屏分辨率不同（副屏在右、更高）", "主屏在右、副屏负坐标且更高", "两屏对角相邻（只在角上接触）"] {
            let a = MultiDisplayTests.arrangements.first { $0.name == name }!
            let s = setUpDisplays(a, mainOnly: false, mode: .hard)
            XCTAssertGreaterThan(DisplayDiagnostics.deadZoneArea(regions: s.regions), 0.1, name)
        }
    }

    // MARK: - 3. 每种布局 × 每种边界模式跑世界

    /// 主矩阵：布局 × 五种`boundaryMode`，各出生4只跑150帧，逐条检查两个致命判据。
    func testBalloonsStayInsideSomeRegionForEveryArrangementAndMode() throws {
        var failures: [String] = []
        print("\n== 布局 × 边界模式（4只、150帧） ==")
        print("布局\t模式\t结论")
        for a in MultiDisplayTests.worldArrangements {
            for mode in BoundaryMode.allCases {
                let setup = setUpDisplays(a, mainOnly: false, mode: mode)
                let world = makeWorld(mode: mode, maxCount: 8)
                let snap = try step(world, regions: setup.regions, frames: MultiDisplayTests.frames(150),
                                commands: [.addBalloon(shape: .round, color: .ice,
                                                       count: MultiDisplayTests.balloons(4))])
                let v = judge(snap, setup: setup)
                print("\(a.name)\t\(mode.rawValue)\t\(snap.balloons.count)只：\(v.summary)")
                if !v.isAcceptable(mode: mode) { failures.append("\(a.name)／\(mode.rawValue)：\(v.summary)") }
            }
        }
        XCTAssertTrue(failures.isEmpty, "以下组合出现了根因候选：\n" + failures.joined(separator: "\n"))
    }

    // MARK: - 4. 切换「仅在主显示器上运行」

    /// 开 → 关 → 开。切换只换区域，不该让任何已经存在的气球落到区域外。
    /// 关掉的那一步是需求方报缺陷的那一步。
    func testTogglingMainOnlyKeepsEveryBalloonInsideSomeRegion() throws {
        var failures: [String] = []
        for a in MultiDisplayTests.worldArrangements where a.screens.count > 1 {
            for mode in BoundaryMode.allCases {
                let onlyMain = setUpDisplays(a, mainOnly: true, mode: mode)
                let all = setUpDisplays(a, mainOnly: false, mode: mode)
                let world = makeWorld(mode: mode, maxCount: 8)
                _ = try step(world, regions: onlyMain.regions, frames: MultiDisplayTests.frames(90),
                         commands: [.addBalloon(shape: .round, color: .ice,
                                                count: MultiDisplayTests.balloons(3))])
                // 关掉开关：区域变多
                let afterOff = try step(world, regions: all.regions, frames: MultiDisplayTests.frames(90))
                let vOff = judge(afterOff, setup: all)
                if !vOff.isAcceptable(mode: mode) { failures.append("\(a.name)／\(mode.rawValue)／关掉开关：\(vOff.summary)") }
                // 再打开：区域回到只有主屏，副屏上的气球会立刻落到区域外，硬边界要把它们推回来
                let afterOn = try step(world, regions: onlyMain.regions, frames: MultiDisplayTests.frames(300))
                let vOn = judge(afterOn, setup: onlyMain)
                if !vOn.isAcceptable(mode: mode) { failures.append("\(a.name)／\(mode.rawValue)／再打开开关：\(vOn.summary)") }
            }
        }
        XCTAssertTrue(failures.isEmpty, "以下切换出现了根因候选：\n" + failures.joined(separator: "\n"))
    }

    // MARK: - 5. 区域一度为空再恢复

    /// 显示器热插拔、睡眠唤醒都可能让`NSScreen.screens`短暂为空，`regions`随之为空。
    /// 空区域期间世界的`allowedBounds`是nil：出生退回原点、`removeAll`的兜底会认为「离开了所有显示器」。
    /// 恢复之后气球必须还在、且都回到某个区域里。
    func testRegionsGoEmptyThenComeBack() throws {
        for a in MultiDisplayTests.worldArrangements {
            for mode in BoundaryMode.allCases {
                let all = setUpDisplays(a, mainOnly: false, mode: mode)
                let world = makeWorld(mode: mode, maxCount: 8)
                let count = MultiDisplayTests.balloons(3)
                let before = try step(world, regions: all.regions, frames: MultiDisplayTests.frames(90),
                                  commands: [.addBalloon(shape: .round, color: .ice, count: count)])
                XCTAssertEqual(before.balloons.count, count, "\(a.name)／\(mode.rawValue)")
                let empty = try step(world, regions: [], frames: MultiDisplayTests.frames(60))
                XCTAssertEqual(empty.balloons.count, count,
                               "\(a.name)／\(mode.rawValue)：区域为空期间不该丢气球（只有`isRemoving`的才该销毁）")
                let after = try step(world, regions: all.regions, frames: MultiDisplayTests.frames(300))
                XCTAssertEqual(after.balloons.count, count, "\(a.name)／\(mode.rawValue)：区域恢复后气球数")
                let v = judge(after, setup: all)
                XCTAssertTrue(v.isAcceptable(mode: mode), "\(a.name)／\(mode.rawValue)：区域恢复后 \(v.summary)")
            }
        }
    }

    // MARK: - 6. 出生就在区域外（死区）

    /// 高度不一致的两屏：在外接矩形上随机的出生点有相当比例落进死区。
    /// 这一条量出「出生当帧就在所有区域之外」的比例，以及硬边界要多少帧才把它拉回来。
    func testSpawnIntoDeadZone() throws {
        let a = MultiDisplayTests.arrangements.first { $0.name == "两屏分辨率不同（副屏在右、更高）" }!
        let setup = setUpDisplays(a, mainOnly: false, mode: .hard)
        var outsideAtBirth = 0
        var totalBorn = 0
        var stillOutsideAfter600 = 0
        for seed in UInt64(1)...UInt64(MultiDisplayTests.runsFullMatrix ? 8 : 4) {
            let world = makeWorld(mode: .hard, maxCount: 16, seed: seed)
            let born = try step(world, regions: setup.regions, frames: 1,
                            commands: [.addBalloon(shape: .round, color: .ice, count: 8)])
            totalBorn += born.balloons.count
            outsideAtBirth += judge(born, setup: setup).outsideAllRegions.count
            let later = try step(world, regions: setup.regions, frames: MultiDisplayTests.frames(300))
            stillOutsideAfter600 += judge(later, setup: setup).outsideAllRegions.count
        }
        print(String(format: "\n== 死区出生（分辨率不同的两屏，8个种子×8只） ==\n出生当帧在区域外：%d／%d（%.1f%%）\n300帧后仍在区域外：%d",
                     outsideAtBirth, totalBorn, totalBorn > 0 ? Double(outsideAtBirth) / Double(totalBorn) * 100 : 0,
                     stillOutsideAfter600))
        XCTAssertEqual(stillOutsideAfter600, 0,
                       "硬边界应当在5秒内把死区里的气球推回某块显示器；没推回来就是根因")
    }

    // MARK: - 7. displayScale漂移（`applyDisplayScale`在启动时没被调用）

    /// `AppDelegate.applyDisplayScale`原先只在设置变更时调用，启动后`displayScale`一直是出厂的1/8。
    /// 于是**第一次**动任何显示相关设置（包括拨「仅在主显示器上运行」这个开关本身）时，
    /// `displayScale`会跳到1/8×0.7，`pointsPerMeter`变到七成，米到点的换算整体缩放一次。
    /// 这一条量出跳变的幅度，并检查已有气球会不会被换算到屏幕之外。
    func testDisplayScaleJumpMovesBalloonsOnScreen() throws {
        let a = MultiDisplayTests.arrangements[1]
        let launch = setUpDisplays(a, mainOnly: true, mode: .hard, displayScale: 1.0 / 8.0)
        let shrunk = 1.0 / 8.0 * SettingsStore.defaultSizeShrink
        let afterSettings = setUpDisplays(a, mainOnly: false, mode: .hard, displayScale: shrunk)
        XCTAssertLessThan(afterSettings.pointsPerMeter, launch.pointsPerMeter)
        XCTAssertEqual(afterSettings.pointsPerMeter / launch.pointsPerMeter,
                       SettingsStore.defaultSizeShrink, accuracy: 1e-9)

        // 启动比例下靠右边界出生的气球，换算比例一跳，屏幕位置整体左移
        let world = makeWorld(mode: .hard, maxCount: 8)
        let snap = try step(world, regions: launch.regions, frames: 60,
                        commands: [.addBalloon(shape: .round, color: .ice, count: 4)])
        var maxShift = 0.0
        for b in snap.balloons {
            let c = Vector2(x: Double(b.centroid.x), y: Double(b.centroid.y))
            let before = c.x * launch.pointsPerMeter
            let after = c.x * afterSettings.pointsPerMeter
            maxShift = max(maxShift, abs(before - after))
        }
        print(String(format: "\n== displayScale漂移 ==\n启动pointsPerMeter=%.2f，设置变更后=%.2f（%.0f%%）；已有气球最大横向跳变%.1f点",
                     launch.pointsPerMeter, afterSettings.pointsPerMeter,
                     SettingsStore.defaultSizeShrink * 100, maxShift))
        // 反方向（用户把「默认气球大小」调大）会把气球换算到屏幕之外，那才是「看不见」
        let enlarged = setUpDisplays(a, mainOnly: false, mode: .hard, displayScale: 1.0 / 8.0 * 2.0)
        var offScreen = 0
        for b in snap.balloons {
            let c = Vector2(x: Double(b.centroid.x), y: Double(b.centroid.y))
            let p = NSPoint(x: c.x * enlarged.pointsPerMeter, y: c.y * enlarged.pointsPerMeter)
            let pick = DisplayDiagnostics.surfaceIndex(centerPoints: p, layer: b.layer, surfaces: enlarged.surfaces)
            if pick.index == nil || pick.usedFallback
                || !enlarged.surfaces.contains(where: { $0.screenFrame.contains(p) }) { offScreen += 1 }
        }
        print("把比例放大一倍后，按旧世界坐标换算落到所有屏幕之外的气球：\(offScreen)／\(snap.balloons.count)")
    }

    // MARK: - 8. 归属判定本身

    /// 归属退回分支：质心不在任何同层级表面里时会退回「第一张同层级表面」，
    /// 于是被画到另一块屏幕的坐标系里，屏幕上等于消失。这一条把失败模式本身钉住。
    func testFallbackSurfaceIsReportedAsAnomaly() {
        let a = MultiDisplayTests.arrangements[1]
        let setup = setUpDisplays(a, mainOnly: false, mode: .hard)
        // 落在两块屏幕之外的点（y为负）
        let outside = NSPoint(x: 100, y: -50)
        let pick = DisplayDiagnostics.surfaceIndex(centerPoints: outside, layer: .normal, surfaces: setup.surfaces)
        XCTAssertNotNil(pick.index)
        XCTAssertTrue(pick.usedFallback, "屏幕外的点应当被标成「退回」")
        XCTAssertEqual(setup.surfaces[pick.index!].displayID, 1,
                       "退回时要选最近的那块屏幕（x=100离主屏最近），不是数组里的第一张")
        // 反过来：靠副屏那边的屏幕外点要退回到副屏
        let nearSecond = DisplayDiagnostics.surfaceIndex(centerPoints: NSPoint(x: 2500, y: -50),
                                                          layer: .normal, surfaces: setup.surfaces)
        XCTAssertEqual(setup.surfaces[try! XCTUnwrap(nearSecond.index)].displayID, 2)

        var snapshot = DisplayStateSnapshot()
        snapshot.screens = a.screens
        snapshot.selectedDisplayIDs = setup.selected.map { $0.displayID }
        snapshot.regions = setup.regions
        snapshot.surfaces = setup.surfaces
        snapshot.pointsPerMeter = setup.pointsPerMeter
        snapshot.balloons = [BalloonProbe(id: 1, shape: "round", layer: .normal,
                                          centroidWorld: Vector2(x: Double(outside.x) / setup.pointsPerMeter,
                                                                 y: Double(outside.y) / setup.pointsPerMeter),
                                          centroidPoints: outside,
                                          boxWorld: BoardRect(x: 0, y: 0, width: 0.1, height: 0.1),
                                          fillRatio: 1)]
        snapshot.registeredShapes = ["round"]
        let codes = DisplayDiagnostics.analyze(snapshot).map { $0.code }
        XCTAssertTrue(codes.contains("balloonOnFallbackSurface"), "实得：\(codes)")
        XCTAssertTrue(codes.contains("balloonOutsideAllRegions"), "实得：\(codes)")
    }

    /// 表面数为0而气球数不为0要被判成致命项（决策137那条日志想抓的正是这个）。
    func testNoSurfacesWithBalloonsIsFatal() {
        var snapshot = DisplayStateSnapshot()
        snapshot.screens = [MultiDisplayTests.main13]
        snapshot.selectedDisplayIDs = [1]
        snapshot.pointsPerMeter = 643
        snapshot.regions = DisplayManager.regions(screens: snapshot.screens, pointsPerMeter: 643)
        snapshot.surfaces = []
        snapshot.balloons = [BalloonProbe(id: 1, shape: "round", layer: .normal,
                                          centroidWorld: Vector2(x: 1, y: 0.7),
                                          centroidPoints: NSPoint(x: 643, y: 450),
                                          boxWorld: BoardRect(x: 0.9, y: 0.6, width: 0.2, height: 0.2),
                                          fillRatio: 1)]
        let codes = DisplayDiagnostics.analyze(snapshot).map { $0.code }
        XCTAssertTrue(codes.contains("noSurfaces"), "实得：\(codes)")
    }

    /// 没绑设备的层与错位的覆盖窗口都要被抓出来（决策98是前者，后者是多屏下的新假设：
    /// `NSWindow(contentRect:…screen:)`里contentRect与screen的口径如果不一致，
    /// 副屏的覆盖窗口会被放到屏幕之外，而`screenFrame`仍然是对的，气球「归属正确却看不见」）。
    func testSurfaceHealthAnomalies() {
        let a = MultiDisplayTests.arrangements[1]
        let setup = setUpDisplays(a, mainOnly: false, mode: .hard)
        var snapshot = DisplayStateSnapshot()
        snapshot.screens = a.screens
        snapshot.selectedDisplayIDs = setup.selected.map { $0.displayID }
        snapshot.regions = setup.regions
        snapshot.pointsPerMeter = setup.pointsPerMeter

        snapshot.surfaces = setup.surfaces
        XCTAssertTrue(DisplayDiagnostics.analyze(snapshot).isEmpty,
                      "健康的两屏配置不该有异常：\(DisplayDiagnostics.analyze(snapshot).map { $0.code })")

        var broken = setup.surfaces
        broken[3].hasMetalDevice = false
        snapshot.surfaces = broken
        XCTAssertTrue(DisplayDiagnostics.analyze(snapshot).map { $0.code }.contains("layerWithoutDevice"))

        broken = setup.surfaces
        // 副屏的覆盖窗口被放到了「屏幕原点 + 屏幕原点」处
        for i in broken.indices where broken[i].displayID == 2 {
            broken[i].windowFrame = broken[i].screenFrame.offsetBy(dx: broken[i].screenFrame.minX,
                                                                   dy: broken[i].screenFrame.minY)
        }
        snapshot.surfaces = broken
        XCTAssertTrue(DisplayDiagnostics.analyze(snapshot).map { $0.code }.contains("surfaceWindowOffScreen"))

        broken = setup.surfaces
        broken.removeAll { $0.displayID == 2 && $0.layer == .front }
        snapshot.surfaces = broken
        let codes = DisplayDiagnostics.analyze(snapshot).map { $0.code }
        XCTAssertTrue(codes.contains("missingLayerForScreen") || codes.contains("surfaceCountMismatch"), "实得：\(codes)")
    }

    // MARK: - 8b. 「广域」模式的死区：已复现

    /// **已复现的那一条**：`boundaryMode == .wideArea`时墙按各屏**外接矩形**建（`PhysicsWorld`第1491行
    /// `if let bounds = lastObstacles.allowedBounds { frameWalls = walls(of: bounds) }`），
    /// 于是两屏高度不一致或对角相邻时，气球可以停在外接矩形里**不属于任何显示器**的死区，
    /// 而且没有任何力会把它拉回来（`accumulateLateralAttraction`只按minX/maxX拉横向，纵向不管）。
    /// 修改前的归属判定会把它退回「同层级的第一张表面」，画到另一块屏幕的坐标系里，屏幕上整只消失；
    /// 现在退回到**最近**的那张，至少被屏幕边缘裁掉一部分而不是整只不见。
    func testWideAreaLeavesBalloonsInTheDeadZone() throws {
        var total = 0
        var outside = 0
        print("\n== 广域模式的死区留驻（已复现） ==")
        print("布局\t区域外／总数\t最远距离（m）\t是否都退回到最近的表面")
        for name in ["两屏分辨率不同（副屏在右、更高）", "主屏在右、副屏负坐标且更高", "两屏对角相邻（只在角上接触）"] {
            let a = MultiDisplayTests.arrangements.first { $0.name == name }!
            let setup = setUpDisplays(a, mainOnly: false, mode: .wideArea)
            let world = makeWorld(mode: .wideArea, maxCount: 12)
            let snap = try step(world, regions: setup.regions, frames: 300,
                            commands: [.addBalloon(shape: .round, color: .ice, count: 6)])
            // 这一条是「已复现」的证据，不缩规模：6只、300帧固定
            let v = judge(snap, setup: setup)
            total += snap.balloons.count
            outside += v.outsideAllRegions.count
            print(String(format: "%@\t%d／%d\t%.3f\t%@", name, v.outsideAllRegions.count,
                         snap.balloons.count, v.worstDistanceMeters,
                         v.fallbackNotNearest.isEmpty ? "是" : "否（\(v.fallbackNotNearest.count)只没有）"))
            XCTAssertTrue(v.fallbackNotNearest.isEmpty, "\(name)：退回分支必须选最近的表面")
        }
        XCTAssertGreaterThan(outside, 0,
                             "广域模式下死区留驻是已复现的现象；这条断言是为了在修好之后立刻知道（届时改为等于0）")
        print("合计：\(outside)／\(total)只停在死区")
    }

    // MARK: - 9. 报告能写出来

    func testReportWritesToFile() throws {
        let a = MultiDisplayTests.arrangements[3]
        let setup = setUpDisplays(a, mainOnly: false, mode: .hard)
        var snapshot = DisplayStateSnapshot()
        snapshot.reason = "单元测试"
        snapshot.screens = a.screens
        snapshot.selectedDisplayIDs = setup.selected.map { $0.displayID }
        snapshot.regions = setup.regions
        snapshot.surfaces = setup.surfaces
        snapshot.pointsPerMeter = setup.pointsPerMeter
        snapshot.displayScale = 1.0 / 8.0
        let dir = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("BalloonSpaceDiagnostics-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = try XCTUnwrap(DisplayDiagnostics.write(snapshot, directory: dir))
        let text = try String(contentsOf: url, encoding: .utf8)
        for needle in ["显示器状态快照", "== NSScreen", "== 参与的显示器与允许区域", "== 覆盖表面", "== 气球"] {
            XCTAssertTrue(text.contains(needle), "报告里缺少「\(needle)」")
        }
        XCTAssertTrue(text.contains("displayID=2"), "报告里应当有副屏")
        print("\n== 报告样例 ==\n" + text)
    }
}
