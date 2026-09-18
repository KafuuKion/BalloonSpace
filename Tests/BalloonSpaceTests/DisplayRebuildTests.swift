import XCTest
import AppKit
import Metal
import BalloonCore
@testable import BalloonSpace

/// 切换显示器选择后表面必须重建成功（需求方2026-09-16：关掉「仅在主显示器上运行」后气球全消失，
/// 只能重开应用）。这条直接对着「重建之后还有没有表面、层有没有绑设备」断言。
final class DisplayRebuildTests: XCTestCase {

    /// 这几条会在**真实**屏幕上建表面，`makeSurface`默认会把覆盖窗口`orderFrontRegardless`到桌面上。
    /// 决策106 定的是「测试一律离屏」，需求方又常常在同一台机器上实机测试，所以整个类关掉上屏
    /// （`LayerManager.suppressesOrderFrontForTesting`）。窗口的`frame`不依赖有没有上屏，
    /// 这几条要验的东西一个都没少；唯一的差别是`NSWindow.isVisible`为假，见下面对
    /// `surfaceWindowHidden`的显式排除。
    override func setUp() {
        super.setUp()
        LayerManager.suppressesOrderFrontForTesting = true
    }

    override func tearDown() {
        LayerManager.suppressesOrderFrontForTesting = false
        super.tearDown()
    }

    private func makeManagers() throws -> (LayerManager, DisplayManager) {
        try XCTSkipIf(MTLCreateSystemDefaultDevice() == nil, "没有可用的Metal设备")
        try XCTSkipIf(NSScreen.screens.isEmpty, "没有可用的屏幕")
        return (LayerManager(), DisplayManager())
    }

    /// 只在主屏 → 全部显示器 → 再切回来，每一步都要有表面、且每个层都绑了设备。
    func testRebuildKeepsSurfacesAcrossDisplaySelection() throws {
        let (layers, displays) = try makeManagers()
        defer { layers.teardown() }

        displays.mainOnly = true
        displays.refresh()
        layers.rebuild(displays: displays)
        var report = layers.debugSurfaceReport
        XCTAssertGreaterThan(report.count, 0, "只在主屏时应当建出表面")
        XCTAssertTrue(report.allHaveDevice, "层没绑设备的话nextDrawable()一律返回nil（决策98）")
        let mainOnlyCount = report.count

        // 关掉「仅在主显示器上运行」
        displays.mainOnly = false
        displays.refresh()
        layers.rebuild(displays: displays)
        report = layers.debugSurfaceReport
        XCTAssertGreaterThan(report.count, 0, "关掉「仅在主显示器上运行」之后表面不能变成空")
        XCTAssertTrue(report.allHaveDevice)
        XCTAssertGreaterThanOrEqual(report.count, mainOnlyCount, "显示器只会变多，表面数不该变少")

        // 再切回来
        displays.mainOnly = true
        displays.refresh()
        layers.rebuild(displays: displays)
        report = layers.debugSurfaceReport
        XCTAssertEqual(report.count, mainOnlyCount)
        XCTAssertTrue(report.allHaveDevice)
    }

    /// 真机路径上的诊断探针（决策168）：本机是单屏，这条只核对「探针报出来的量与真实对象一致」，
    /// 多屏布局的判据由离屏的`MultiDisplayTests`覆盖。跑的是`DisplayRebuildTests`已有的那套表面，
    /// 不额外往屏幕上开窗口（需求方要求测试一律离屏，决策106）。
    func testSurfaceProbesReflectTheRealSurfaces() throws {
        let (layers, displays) = try makeManagers()
        defer { layers.teardown() }
        displays.mainOnly = true
        displays.refresh()
        layers.rebuild(displays: displays)

        let probes = layers.surfaceProbes
        XCTAssertEqual(probes.count, layers.debugSurfaceReport.count)
        XCTAssertEqual(probes.count, BalloonLayer.allCases.count, "单屏三张表面")
        for p in probes {
            XCTAssertTrue(p.hasMetalDevice, "\(p.layer.rawValue)：没绑设备的层nextDrawable恒为nil（决策98）")
            XCTAssertGreaterThan(p.drawableSize.width, 0)
            XCTAssertGreaterThan(p.drawableSize.height, 0)
            XCTAssertEqual(p.windowFrame.origin.x, p.screenFrame.origin.x, accuracy: 1,
                           "覆盖窗口必须真的盖在它该盖的屏幕上（多屏下这条是关键判据）")
            XCTAssertEqual(p.windowFrame.origin.y, p.screenFrame.origin.y, accuracy: 1)
            XCTAssertEqual(p.windowFrame.width, p.screenFrame.width, accuracy: 1)
            XCTAssertEqual(p.windowFrame.height, p.screenFrame.height, accuracy: 1)
            XCTAssertEqual(p.drawableSize.width, p.screenFrame.width * p.contentsScale, accuracy: 1)
        }
        XCTAssertEqual(Set(probes.map { $0.layer }), Set(BalloonLayer.allCases))

        // 同一份探针交给分析：单屏健康配置不该报出致命项
        var snapshot = DisplayStateSnapshot()
        snapshot.screens = NSScreen.screens.map { screen in
            let id = displays.displayID(of: screen)
            return ScreenProbe(displayID: Int(id), frame: screen.frame, visibleFrame: screen.visibleFrame,
                               backingScaleFactor: Double(screen.backingScaleFactor),
                               physicalWidthMillimeters: Double(CGDisplayScreenSize(id).width))
        }
        snapshot.selectedDisplayIDs = displays.displays.map { $0.id }
        snapshot.regions = displays.regions
        snapshot.surfaces = probes
        snapshot.pointsPerMeter = displays.pointsPerMeter
        snapshot.displayScale = displays.displayScale
        snapshot.usedFallbackScale = displays.usedFallbackScale
        // 排除`surfaceWindowHidden`：这个类故意不把覆盖窗口上屏（见`setUp`），`isVisible`因此为假。
        // 其余判据一条不少，包括这次要守的`surfaceWindowOffScreen`。
        let fatal = DisplayDiagnostics.analyze(snapshot)
            .filter { $0.severity == .fatal && $0.code != "surfaceWindowHidden" }
        XCTAssertTrue(fatal.isEmpty, "本机健康配置报出了致命项：\(fatal.map { "\($0.code)：\($0.detail)" })")
    }

    /// 连续重建多次不应当泄漏或清空表面（设置页里反复拨开关）。
    func testRepeatedRebuildIsStable() throws {
        let (layers, displays) = try makeManagers()
        defer { layers.teardown() }
        displays.mainOnly = false
        displays.refresh()
        layers.rebuild(displays: displays)
        let baseline = layers.debugSurfaceReport.count
        XCTAssertGreaterThan(baseline, 0)
        for _ in 0..<5 {
            displays.refresh()
            layers.rebuild(displays: displays)
        }
        let report = layers.debugSurfaceReport
        XCTAssertEqual(report.count, baseline, "反复重建后表面数要稳定")
        XCTAssertTrue(report.allHaveDevice)
    }
}

extension DisplayRebuildTests {
    /// 表面被清空之后，只要还有气球要画，render要能当场重建出来（自愈），
    /// 而不是一直空着等用户重开应用。
    func testRenderRebuildsWhenSurfacesVanish() throws {
        let (layers, displays) = try makeManagersForSelfHeal()
        defer { layers.teardown() }
        displays.mainOnly = true
        displays.refresh()
        layers.rebuild(displays: displays)
        XCTAssertGreaterThan(layers.debugSurfaceReport.count, 0)

        layers.teardown()
        XCTAssertEqual(layers.debugSurfaceReport.count, 0)

        let p = SIMD2<Float>(0.1, 0.1)
        let v1: SIMD2<Float> = SIMD2(0.15, 0.1)
        let v2: SIMD2<Float> = SIMD2(0.1, 0.15)
        let balloon = BalloonSnapshot(
            id: 1, shape: .round, color: .ice, layer: .normal,
            vertices: [p, v1, v2], loopSizes: [3],
            lambdaPerVertex: [1, 1, 1], regionShape: [0],
            nozzle: NozzleSnapshot(base: p, axis: SIMD2(0, -1), isTied: true, lipWidth: 0.01),
            contactNormals: [], isSelected: false, isGrabbed: false, isPinned: false,
            isAutoInflating: false, pressureDeltaPa: 0, totalMoles: 1, fillRatio: 1,
            dominantSpecies: .air, centroid: p)
        let snap = WorldSnapshot(tick: 1, simTime: 0, balloons: [balloon], connections: [],
                                 sharedNozzleNodes: [], isPaused: false, effectiveTimeScale: 1, stepDuration: 0)
        layers.render(snap, displays: displays)
        XCTAssertGreaterThan(layers.debugSurfaceReport.count, 0, "有气球要画时表面应当被自动重建")
    }

    private func makeManagersForSelfHeal() throws -> (LayerManager, DisplayManager) {
        try XCTSkipIf(MTLCreateSystemDefaultDevice() == nil, "没有可用的Metal设备")
        try XCTSkipIf(NSScreen.screens.isEmpty, "没有可用的屏幕")
        return (LayerManager(), DisplayManager())
    }
}
