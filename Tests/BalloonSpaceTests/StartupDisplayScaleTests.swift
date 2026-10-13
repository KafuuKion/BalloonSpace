import XCTest
import AppKit
import BalloonCore
@testable import BalloonSpace

/// 0.10.0 显示回归的回归测试（决策183）。
///
/// 现象：需求方实机双屏、「仅在主显示器上运行」一直开着，0.10.0 一只气球都看不到，
/// 添加、移除、拨开关后重开都不行；把决策179 加在启动路径上的`applyDisplayScale()`加第二次
/// `refresh()`回退掉（0.10.1）就正常。
///
/// 真因不在多屏路径上，而在**配置迁移**：`SettingsStore.load`是`migrate(...).clamped()`，
/// 而`migrate`把「还没回填」的哨兵值置0之后，`clamped()`当场把0抬到下限0.1
/// （`AppSettings.clamped()`）。于是`AppDelegate.backfillDefaultBalloonSize`的
/// 「`<= 0`才回填」判据对**任何已经存在settings.json的用户**都永远不成立，
/// 「默认气球大小」被钉死在0.1%。0.9.0／0.10.1 启动时不调`applyDisplayScale`，
/// 这个0.1%一直是死的；0.10.0 把它挪到启动路径上，0.1%当场变成`pointsPerMeter` 4.96，
/// 一只球在屏幕上只有1.5点宽——归属、区域、表面全都正确，所以原来的24条判据一条都不报。
///
/// 全部离屏：构造`ScreenProbe`，走`DisplayManager`的纯函数与真正的`PhysicsWorld`，
/// 不开NSWindow、不读真实`NSScreen`。
final class StartupDisplayScaleTests: XCTestCase {

    // MARK: 场景：双屏（副屏在左、origin.x为负、分辨率不同）加「仅在主显示器上运行」

    static let main13 = ScreenProbe(displayID: 1, frame: NSRect(x: 0, y: 0, width: 1512, height: 982),
                                    backingScaleFactor: 2, physicalWidthMillimeters: 294)
    static let second = ScreenProbe(displayID: 2, frame: NSRect(x: -2560, y: -229, width: 2560, height: 1440),
                                    backingScaleFactor: 1, physicalWidthMillimeters: 597)
    static let screens = [main13, second]

    /// 一次启动的结果（走产品代码：`AppDelegate.backfillPercent` / `AppDelegate.displayScale` /
    /// `DisplayManager.select` / `pointsPerMeter` / `regions`）。
    struct Launch {
        var percent: Double
        var displayScale: Double
        var pointsPerMeter: Double
        var regions: [DisplayRegion]
        var surfaces: [SurfaceProbe]
        var selected: [ScreenProbe]
    }

    /// 复现`AppDelegate.applicationDidFinishLaunching`的显示段：
    /// `applyDisplaySelection → refresh → backfillDefaultBalloonSize → applyDisplayScale → refresh`。
    /// `applyScaleAtStartup`为false即0.9.0／0.10.1 的顺序（不调`applyDisplayScale`）。
    func launch(settingsDirectory dir: URL, applyScaleAtStartup: Bool,
                mainOnly: Bool = true, mode: BoundaryMode = .hard) -> Launch {
        let store = SettingsStore(directory: dir)
        let screens = StartupDisplayScaleTests.screens
        let mainProbe = screens.first { $0.isMain }!
        let widthPoints = Double(mainProbe.frame.width)
        let widthMM = mainProbe.physicalWidthMillimeters

        // applyDisplaySelection：这里只有「仅主屏」与模式两项会影响下面的选择
        // 第一次 refresh：displayScale 还是出厂的 1/8
        var displayScale = 1.0 / 8.0
        // backfillDefaultBalloonSize
        if let percent = AppDelegate.backfillPercent(current: store.settings.defaultBalloonSizePercent,
                                                     screenWidthPoints: widthPoints,
                                                     screenWidthMillimeters: widthMM) {
            store.update { $0.defaultBalloonSizePercent = percent }
        }
        // applyDisplayScale（决策179 加的那一步）
        if applyScaleAtStartup,
           let scale = AppDelegate.displayScale(percent: store.settings.defaultBalloonSizePercent,
                                                screenWidthPoints: widthPoints, screenWidthMillimeters: widthMM) {
            displayScale = scale
        }
        // 第二次 refresh
        let ppm = DisplayManager.pointsPerMeter(main: mainProbe, displayScale: displayScale).value
        let selected = DisplayManager.select(screens: screens, mainOnly: mainOnly, mode: mode,
                                             selectedDisplayIDs: [], mainDisplayID: mainProbe.displayID)
        let regions = DisplayManager.regions(screens: selected, pointsPerMeter: ppm)
        // layers.rebuild：每块参与的显示器三张表面
        let surfaces = selected.flatMap { s in
            BalloonLayer.allCases.map {
                SurfaceProbe(displayID: s.displayID, layer: $0, screenFrame: s.frame,
                             contentsScale: s.backingScaleFactor)
            }
        }
        return Launch(percent: store.settings.defaultBalloonSizePercent, displayScale: displayScale,
                      pointsPerMeter: ppm, regions: regions, surfaces: surfaces, selected: selected)
    }

    /// 临时的设置目录；`contents`非空时先写成settings.json。
    func settingsDirectory(_ contents: String) -> URL {
        let dir = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("BalloonSpaceSettings-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        if !contents.isEmpty {
            try? contents.data(using: .utf8)!.write(to: dir.appendingPathComponent("settings.json"))
        }
        return dir
    }

    /// 老配置：`schemaVersion=1`、没有`defaultBalloonSizePercent`这个键（v2才加的）。
    /// 需求方就是这一份——他从早期版本一路用下来，配置文件一直在。
    static let legacySettingsJSON = "{\"schemaVersion\":1}"

    // MARK: 世界

    func makeWorld(maxCount: Int, seed: UInt64 = 7) -> PhysicsWorld {
        var s = PhysicsSettings()
        s.maxBalloonCount = maxCount
        s.boundaryMode = .hard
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

    /// 把一次启动加一份世界快照组装成`DisplayStateSnapshot`，走的是与`balloonctl displays`同一份判据。
    func snapshot(_ launch: Launch, world snap: WorldSnapshot) -> DisplayStateSnapshot {
        var out = DisplayStateSnapshot()
        out.reason = "回归测试：双屏加仅主屏的启动序列"
        out.screens = StartupDisplayScaleTests.screens
        out.selectedDisplayIDs = launch.selected.map { $0.displayID }
        out.regions = launch.regions
        out.surfaces = launch.surfaces
        out.pointsPerMeter = launch.pointsPerMeter
        out.displayScale = launch.displayScale
        out.defaultBalloonSizePercent = launch.percent
        out.expectedDisplayScale = launch.displayScale
        out.mainDisplayOnly = true
        out.registeredShapes = ["round"]
        out.balloons = snap.balloons.map { b in
            var minX = Double.infinity, minY = Double.infinity
            var maxX = -Double.infinity, maxY = -Double.infinity
            for v in b.vertices {
                minX = min(minX, Double(v.x)); maxX = max(maxX, Double(v.x))
                minY = min(minY, Double(v.y)); maxY = max(maxY, Double(v.y))
            }
            let box = b.vertices.isEmpty ? BoardRect(x: 0, y: 0, width: 0, height: 0)
                : BoardRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
            let c = Vector2(x: Double(b.centroid.x), y: Double(b.centroid.y))
            return BalloonProbe(id: b.id, shape: b.shape.rawValue, layer: b.layer,
                                centroidWorld: c,
                                centroidPoints: NSPoint(x: c.x * launch.pointsPerMeter,
                                                        y: c.y * launch.pointsPerMeter),
                                boxWorld: box, fillRatio: b.fillRatio)
        }
        return out
    }

    /// 屏幕上最宽的那只气球有多少点。
    func widestBalloonPoints(_ s: DisplayStateSnapshot) -> Double {
        s.balloons.reduce(0.0) { max($0, max($1.boxWorld.width, $1.boxWorld.height) * s.pointsPerMeter) }
    }

    // MARK: - 1. 真因：老配置的「默认气球大小」被`clamped()`钉在下限

    /// `migrate`置0 → `clamped()`抬到0.1 → 回填判据`<= 0`永远不成立。
    /// 这一条直接盯住哨兵值本身，不依赖任何几何。
    func testLegacySettingsStillTriggerBackfill() {
        let fresh = SettingsStore(directory: settingsDirectory(""))
        XCTAssertEqual(fresh.settings.defaultBalloonSizePercent, 0, accuracy: 1e-12,
                       "全新安装应当保留「还没回填」的哨兵值0")
        XCTAssertNotNil(AppDelegate.backfillPercent(current: fresh.settings.defaultBalloonSizePercent,
                                                    screenWidthPoints: 1512, screenWidthMillimeters: 294),
                        "全新安装必须回填")

        let legacy = SettingsStore(directory: settingsDirectory(StartupDisplayScaleTests.legacySettingsJSON))
        XCTAssertNotNil(AppDelegate.backfillPercent(current: legacy.settings.defaultBalloonSizePercent,
                                                    screenWidthPoints: 1512, screenWidthMillimeters: 294),
                        String(format: "老配置也必须回填：现在读到的是%.4f%%，"
                               + "`migrate`置的哨兵0被`clamped()`抬到了下限0.1，回填判据于是永远不成立",
                               legacy.settings.defaultBalloonSizePercent))

        // 已经被钉住0.1写进文件的用户（0.10.0 之前就写进去了）也要被修回来
        let pinned = SettingsStore(directory: settingsDirectory(
            "{\"schemaVersion\":7,\"defaultBalloonSizePercent\":0.1}"))
        XCTAssertNotNil(AppDelegate.backfillPercent(current: pinned.settings.defaultBalloonSizePercent,
                                                    screenWidthPoints: 1512, screenWidthMillimeters: 294),
                        String(format: "钉在下限0.1的老配置要被迁移修回来：现在读到%.4f%%",
                               pinned.settings.defaultBalloonSizePercent))
    }

    /// 读不到屏幕物理尺寸时不能回填：那会把与这块屏无关的兜底值永久写进配置。
    func testBackfillWaitsForPhysicalScreenSize() {
        XCTAssertNil(AppDelegate.backfillPercent(current: 0, screenWidthPoints: 1512, screenWidthMillimeters: 0))
        XCTAssertNil(AppDelegate.backfillPercent(current: 0, screenWidthPoints: 0, screenWidthMillimeters: 294))
        XCTAssertNotNil(AppDelegate.backfillPercent(current: 0, screenWidthPoints: 1512, screenWidthMillimeters: 294))
    }

    // MARK: - 2. 回归：走完整启动序列，「有气球却一只都画不出来」必须判红

    /// **这一条是决策183 的守门判据。**老配置加「决策179 的启动序列」，
    /// 在双屏加仅主屏下走完整启动序列，再跑真正的世界，最后用`DisplayDiagnostics`判。
    /// 修好之前：气球1.5点宽，`balloonTooSmallToSee`报致命。
    /// 修好之后：气球回到约137点，一条致命项都没有。
    func testLegacySettingsStartupKeepsBalloonsVisible() throws {
        let launch = launch(settingsDirectory: settingsDirectory(StartupDisplayScaleTests.legacySettingsJSON),
                            applyScaleAtStartup: true)
        XCTAssertEqual(launch.regions.count, 1, "「仅在主显示器上运行」下只有主屏参与")
        XCTAssertEqual(launch.surfaces.count, 3, "一块显示器三张表面")

        let world = makeWorld(maxCount: 8)
        let snap = try step(world, regions: launch.regions, frames: 120,
                        commands: [.addBalloon(shape: .round, color: .ice, count: 3)])
        XCTAssertEqual(snap.balloons.count, 3)

        let state = snapshot(launch, world: snap)
        let anomalies = DisplayDiagnostics.analyze(state)
        let codes = anomalies.filter { $0.severity == .fatal }.map { $0.code }
        let widest = widestBalloonPoints(state)
        let message = String(format: "老配置走决策179 的启动序列："
                             + "默认气球大小=%.4f%%、displayScale=%.8f、pointsPerMeter=%.4f、"
                             + "最宽的气球只有%.2f点、区域宽%.2f m。致命项：%@",
                             launch.percent, launch.displayScale, launch.pointsPerMeter, widest,
                             launch.regions[0].frame.width,
                             codes.isEmpty ? "（无）" : codes.joined(separator: "、"))
        print("\n== 老配置加决策179 启动序列（双屏加仅主屏） ==\n" + message)
        XCTAssertGreaterThan(widest, DisplayDiagnostics.minVisibleBalloonPoints, message)
        XCTAssertTrue(codes.isEmpty, message)
    }

    /// 决策179 原本要修的缺陷：启动与设置变更必须用**同一套**换算比例，
    /// 否则第一次动任何显示相关设置时比例整体跳变一次，已有气球在屏幕上整体位移。
    func testStartupAndSettingsChangeAgreeOnScale() {
        let dir = settingsDirectory(StartupDisplayScaleTests.legacySettingsJSON)
        let started = launch(settingsDirectory: dir, applyScaleAtStartup: true)
        // 设置变更那条路径：`applyDisplaySelection → applyDisplayScale → refresh`
        let afterChange = AppDelegate.displayScale(percent: started.percent,
                                                   screenWidthPoints: 1512, screenWidthMillimeters: 294)
        XCTAssertEqual(try XCTUnwrap(afterChange), started.displayScale, accuracy: 1e-12,
                       "启动与设置变更算出来的displayScale必须一致，否则第一次改显示设置时比例整体跳变")
    }

    /// 回退版（0.9.0／0.10.1）的启动序列量出那个跳变有多大：这是决策179 立项的理由。
    /// 修好之后同一场景的跳变必须是0（上一条保证），这里留着数字做对照。
    func testMeasureScaleJumpOnFirstSettingsChange() throws {
        let dir = settingsDirectory("")   // 全新安装，百分比是出厂的9.07%
        let reverted = launch(settingsDirectory: dir, applyScaleAtStartup: false)   // 0.10.1：维持1/8
        let applied = launch(settingsDirectory: dir, applyScaleAtStartup: true)     // 设置变更后的比例
        XCTAssertEqual(reverted.pointsPerMeter, 642.857142, accuracy: 1e-4)
        XCTAssertEqual(applied.pointsPerMeter, 450.0, accuracy: 1e-4)

        let world = makeWorld(maxCount: 8)
        let snap = try step(world, regions: reverted.regions, frames: 60,
                        commands: [.addBalloon(shape: .round, color: .ice, count: 4)])
        var maxShift = 0.0
        for b in snap.balloons {
            let x = Double(b.centroid.x)
            maxShift = max(maxShift, abs(x * reverted.pointsPerMeter - x * applied.pointsPerMeter))
        }
        print(String(format: "\n== 第一次改显示设置时的比例跳变（0.10.1 的行为） ==\n"
                     + "启动pointsPerMeter=%.2f → 设置变更后=%.2f；已有气球最大横向跳变%.1f点",
                     reverted.pointsPerMeter, applied.pointsPerMeter, maxShift))
        XCTAssertGreaterThan(maxShift, 300, "这就是决策179 要消掉的跳变")
    }
}
