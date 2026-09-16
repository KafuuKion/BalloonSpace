import XCTest
import AppKit
import Metal
import BalloonCore
@testable import BalloonSpace

/// 切换显示器选择后表面必须重建成功（需求方2026-09-16：关掉「仅在主显示器上运行」后气球全消失，
/// 只能重开应用）。这条直接对着「重建之后还有没有表面、层有没有绑设备」断言。
final class DisplayRebuildTests: XCTestCase {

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
