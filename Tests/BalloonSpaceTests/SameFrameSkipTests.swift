import XCTest
import AppKit
import Metal
import BalloonCore
@testable import BalloonSpace

/// 「不提交相同帧」的回归防护（§4，决策184排期批二）：内容与上一次实际提交的逐位相同就整帧跳过，
/// 连`nextDrawable`都不取；内容真的变了要恢复提交；`teardown()`/`rebuild(displays:)`要让下一帧
/// 强制重新提交（否则新表面第一帧会被"看起来没变"拦住，永远画不出东西）。
///
/// 离屏验证：只测状态机（跳过/提交各自的计数器），不测"屏幕上真的刷新了没有"这类可见效果——
/// 今晚机器锁屏、显示器可能休眠，不能靠人眼确认（任务口径）。表面本身沿用既有测试的建法
/// （`DisplayRebuildTests`），用真实`NSScreen`只是为了拿到能通过`nextDrawable`前置检查的
/// `CAMetalLayer`，不依赖屏幕上显示了什么。
final class SameFrameSkipTests: XCTestCase {

    /// 与`DisplayRebuildTests`同理：这几条在真实屏幕上建表面并提交帧，不能让覆盖窗口真的上屏
    /// （决策106「测试一律离屏」，需求方可能正在同一台机器上实机测试）。
    /// `isOnActiveSpace`不受影响（实测：未`orderFront`的`.canJoinAllSpaces`窗口仍返回 true）。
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
        let layers = LayerManager()
        let displays = DisplayManager()
        displays.mainOnly = true
        displays.refresh()
        layers.rebuild(displays: displays)
        return (layers, displays)
    }

    private func balloon(id: BalloonID = 1, x: Float = 0) -> BalloonSnapshot {
        BalloonSnapshot(
            id: id, shape: .round, color: .ice, layer: .normal,
            vertices: [SIMD2<Float>(x, 0), SIMD2<Float>(x + 0.01, 0), SIMD2<Float>(x + 0.01, 0.01), SIMD2<Float>(x, 0.01)],
            loopSizes: [4], lambdaPerVertex: [1, 1, 1, 1], regionShape: [0],
            nozzle: NozzleSnapshot(base: .zero, axis: SIMD2(0, -1), isTied: true, lipWidth: 0.01),
            contactNormals: [], isSelected: false, isGrabbed: false, isPinned: false,
            isAutoInflating: false, pressureDeltaPa: 0, totalMoles: 1, fillRatio: 1,
            dominantSpecies: .air, centroid: SIMD2(x + 0.005, 0.005))
    }

    private func snapshot(tick: Int, simTime: Double, balloons: [BalloonSnapshot]) -> WorldSnapshot {
        WorldSnapshot(tick: tick, simTime: simTime, balloons: balloons, connections: [],
                     sharedNozzleNodes: [], isPaused: false, effectiveTimeScale: 1, stepDuration: 0.001)
    }

    func testIdenticalContentSkipsSecondRender() throws {
        let (layers, displays) = try makeManagers()
        defer { layers.teardown() }

        layers.render(snapshot(tick: 1, simTime: 0, balloons: [balloon()]), displays: displays)
        XCTAssertEqual(layers.committedFrameCount, 1)
        XCTAssertEqual(layers.skippedIdenticalFrameCount, 0)

        // tick/simTime都变了，但气球内容（顶点/颜色/层级等）逐位相同——这两个字段故意不参与比较
        // （§3静止时降频会让它们持续变化，即使视觉上什么都没变）。
        layers.render(snapshot(tick: 2, simTime: 1.0 / 12, balloons: [balloon()]), displays: displays)
        XCTAssertEqual(layers.committedFrameCount, 1, "内容没变就不该再提交一次")
        XCTAssertEqual(layers.skippedIdenticalFrameCount, 1)

        // 再喂一次同样的内容，跳过计数应当继续累加。
        layers.render(snapshot(tick: 3, simTime: 2.0 / 12, balloons: [balloon()]), displays: displays)
        XCTAssertEqual(layers.committedFrameCount, 1)
        XCTAssertEqual(layers.skippedIdenticalFrameCount, 2)
    }

    func testContentChangeResumesCommitting() throws {
        let (layers, displays) = try makeManagers()
        defer { layers.teardown() }

        layers.render(snapshot(tick: 1, simTime: 0, balloons: [balloon(x: 0)]), displays: displays)
        layers.render(snapshot(tick: 2, simTime: 0, balloons: [balloon(x: 0)]), displays: displays)
        XCTAssertEqual(layers.committedFrameCount, 1)
        XCTAssertEqual(layers.skippedIdenticalFrameCount, 1)

        // 顶点真的动了：必须恢复提交。
        layers.render(snapshot(tick: 3, simTime: 0, balloons: [balloon(x: 0.02)]), displays: displays)
        XCTAssertEqual(layers.committedFrameCount, 2, "内容变了要恢复提交")
        XCTAssertEqual(layers.skippedIdenticalFrameCount, 1, "跳过计数不该因为这一帧提交了而变化")
    }

    func testWindowChangeAloneBreaksTheSkip() throws {
        let (layers, displays) = try makeManagers()
        defer { layers.teardown() }

        layers.windows = []
        layers.render(snapshot(tick: 1, simTime: 0, balloons: [balloon()]), displays: displays)
        XCTAssertEqual(layers.committedFrameCount, 1)

        // 气球没变，但窗口障碍物变了（渲染阶段的窗口外投影要用到`windows`）。
        layers.windows = [WindowObstacle(id: 1, frame: BoardRect(x: 0, y: 0, width: 1, height: 1),
                                         velocity: .zero, layer: .normal, cornerRadius: 0.01)]
        layers.render(snapshot(tick: 2, simTime: 0, balloons: [balloon()]), displays: displays)
        XCTAssertEqual(layers.committedFrameCount, 2, "窗口表变了不该被「相同帧」判据拦住")
    }

    // MARK: - 回归修复：`invalidateFrameCache()`与连续跳过上限

    /// 同一份快照中途手动作废缓存（代表"选中集合/光照/材质等不在快照三个直接输入里、但确实
    /// 改变了画面的东西"，见协调者反馈：决策182起右键选中一只静止的球不会改变快照，
    /// 光照/EDR/材质配置也都不在`balloons`/`connections`/`windows`里）：即使内容逐位相同，
    /// 作废之后下一帧也必须重新提交，不能被"看起来没变"拦住。
    func testInvalidateFrameCacheForcesNextRenderToCommitEvenWithIdenticalContent() throws {
        let (layers, displays) = try makeManagers()
        defer { layers.teardown() }

        let snap = snapshot(tick: 1, simTime: 0, balloons: [balloon()])
        layers.render(snap, displays: displays)
        XCTAssertEqual(layers.committedFrameCount, 1)

        // 逐位相同的内容，正常情况下会被跳过。
        layers.render(snap, displays: displays)
        XCTAssertEqual(layers.committedFrameCount, 1)
        XCTAssertEqual(layers.skippedIdenticalFrameCount, 1)

        // 手动作废（代表某个改变画面但不在三个直接输入里的入口，例如选中集合/光照/材质/EDR）：
        layers.invalidateFrameCache()
        layers.render(snap, displays: displays)
        XCTAssertEqual(layers.committedFrameCount, 2, "作废缓存之后即使内容没变也要重新提交一次")
    }

    /// 光照/EDR等属性的`didSet`会自动作废缓存，不需要调用方记得手动调`invalidateFrameCache()`。
    func testLightingPropertyChangeAutomaticallyInvalidatesCache() throws {
        let (layers, displays) = try makeManagers()
        defer { layers.teardown() }

        let snap = snapshot(tick: 1, simTime: 0, balloons: [balloon()])
        layers.render(snap, displays: displays)
        layers.render(snap, displays: displays)
        XCTAssertEqual(layers.committedFrameCount, 1)
        XCTAssertEqual(layers.skippedIdenticalFrameCount, 1)

        layers.globalLightIntensity = 0.5 // 触发didSet
        layers.render(snap, displays: displays)
        XCTAssertEqual(layers.committedFrameCount, 2, "光照强度变了，即使气球快照没变也要重新提交")
    }

    /// 兜底上限：即使某个入口漏调`invalidateFrameCache()`，连续跳过到了上限也要强制提交一帧，
    /// 不能让画面永久卡住（协调者要求的"连续相同快照N+1帧时第N+1帧被强制提交"）。
    func testConsecutiveIdenticalFramesForceCommitAfterCap() throws {
        let (layers, displays) = try makeManagers()
        defer { layers.teardown() }

        let snap = snapshot(tick: 1, simTime: 0, balloons: [balloon()])
        layers.render(snap, displays: displays)
        XCTAssertEqual(layers.committedFrameCount, 1)

        // 再喂上限那么多次同样的内容：全部应该被跳过（含最后一次）。
        for _ in 0..<LayerManager.maxConsecutiveIdenticalFrameSkips {
            layers.render(snap, displays: displays)
        }
        XCTAssertEqual(layers.committedFrameCount, 1, "上限之内应该全部跳过")
        XCTAssertEqual(layers.skippedIdenticalFrameCount, LayerManager.maxConsecutiveIdenticalFrameSkips)

        // 再来一帧同样的内容：必须强制提交，即使内容依然没变。
        layers.render(snap, displays: displays)
        XCTAssertEqual(layers.committedFrameCount, 2, "超过上限要强制提交，不能永远卡在旧帧上")

        // 强制提交之后计数器清零，紧接着的相同内容又能正常跳过一次。
        layers.render(snap, displays: displays)
        XCTAssertEqual(layers.committedFrameCount, 2)
        XCTAssertEqual(layers.skippedIdenticalFrameCount, LayerManager.maxConsecutiveIdenticalFrameSkips + 1)
    }

    /// `teardown()`之后表面是新的（空的），下一帧不能因为「内容和断屏前一样」就被拦住——
    /// 新表面还没画过任何东西，必须整个走完一次。
    func testTeardownInvalidatesCacheSoNextFrameAlwaysCommits() throws {
        let (layers, displays) = try makeManagers()

        layers.render(snapshot(tick: 1, simTime: 0, balloons: [balloon()]), displays: displays)
        XCTAssertEqual(layers.committedFrameCount, 1)

        layers.teardown()
        layers.rebuild(displays: displays)
        defer { layers.teardown() }

        layers.render(snapshot(tick: 2, simTime: 0, balloons: [balloon()]), displays: displays)
        XCTAssertEqual(layers.committedFrameCount, 2, "重建之后第一帧必须整个走完，不能被旧缓存拦住")
    }

    // MARK: - §4「切到别的Space降到idle」判据用的`isOnActiveSpace`

    func testIsOnActiveSpaceFalseWithoutAnySurfaces() {
        let layers = LayerManager()
        XCTAssertFalse(layers.isOnActiveSpace, "没有表面时不该算「在当前Space可见」")
    }

    func testIsOnActiveSpaceTrueAfterRebuildBecauseOverlaysJoinAllSpaces() throws {
        let (layers, _) = try makeManagers()
        defer { layers.teardown() }
        XCTAssertTrue(layers.isOnActiveSpace, "覆盖窗口都是.canJoinAllSpaces，理应在任何当前Space上都可见")
    }
}
