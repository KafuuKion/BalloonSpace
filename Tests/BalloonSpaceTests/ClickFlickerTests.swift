import XCTest
import AppKit
import Metal
import BalloonCore
@testable import BalloonSpace

/// 「点击气球时闪烁一次」的复现与回归防护（需求方2026-09-18）。
///
/// 机理（决策187 前移那条）：点中一只**已退避**的气球，`PhysicsWorld`的`grabBegin`把它的
/// `layer`从`.behind`提到`.front`（`PhysicsWorld.swift:358`，条件是`b.layer != .normal`且没被钉住），
/// 松手时`restoreGrabPromotedLayer`再还回`.behind`。层级一换，`LayerManager.render`就把它从
/// 「那块屏的后方层表面」换到「那块屏的前方层表面」——**两张独立的`CAMetalLayer`**，
/// 各自取自己的`nextDrawable()`、各自呈现，彼此没有任何同步。换表面的那一帧旧表面被画成空、
/// 新表面才刚画上，只要旧表面的「清空」先落到屏幕上，就有一瞬间两张表面都没有这只球。
///
/// 要说清的一点：**转换是`.behind` → `.front`，不是`.normal` → `.front`**。普通层的球点下去
/// 根本不换层（`grabBegin`那道`b.layer != .normal`拦住了），所以只有退避中的球会闪。
/// 而在需求方那台机器上几乎每只球都在退避层（见
/// `data/investigations/vertical-dual-display/README.md`第九节：小主屏上拥挤判据几乎恒真），
/// 于是观感才是「点哪只都闪」。
///
/// 修法：换表面的那一帧**新旧两张表面都画**（`LayerManager.handoverKeys`），
/// 下一帧旧表面上那份自然消失，等价于「延后一帧从旧表面移除」。
/// 交接帧里这只球被画了两遍、位置完全重合，只持续一帧。
///
/// 离屏验证：只看`LayerManager`把每只球分派给了哪几张表面（`lastFrameAssignment`），
/// 不看屏幕上真的闪没闪——「两张`CAMetalLayer`的呈现谁先谁后」是合成器的事，测不了。
/// 能测的是**修好之后不存在「两张表面都没有它」的那一帧**，这正是闪烁的充分条件。
final class ClickFlickerTests: XCTestCase {

    /// 决策106「测试一律离屏」：需求方可能正在同一台机器上实机测试，测试进程不往他屏幕上放窗口。
    override func setUp() {
        super.setUp()
        LayerManager.suppressesOrderFrontForTesting = true
    }

    override func tearDown() {
        LayerManager.suppressesOrderFrontForTesting = false
        super.tearDown()
    }

    // MARK: - 纯函数：交接规则本身（任何机器上都跑，不需要屏幕或Metal）

    func testHandoverKeysDrawsOnBothSurfacesOnlyOnTheSwitchFrame() {
        let existing: Set<String> = ["1/behind", "1/normal", "1/front", "2/front"]
        // 没换表面：只画在当前这张上
        XCTAssertEqual(LayerManager.handoverKeys(current: "1/front", previous: "1/front", existing: existing),
                       ["1/front"])
        // 第一帧（没有上一帧的记录）：只画当前这张，不凭空多画
        XCTAssertEqual(LayerManager.handoverKeys(current: "1/front", previous: nil, existing: existing),
                       ["1/front"])
        // 换表面那一帧：新旧两张都画，新的在前
        XCTAssertEqual(LayerManager.handoverKeys(current: "1/front", previous: "1/behind", existing: existing),
                       ["1/front", "1/behind"])
        // 跨显示器（拖过屏幕边界）同样是换表面，同一条规则
        XCTAssertEqual(LayerManager.handoverKeys(current: "2/front", previous: "1/front", existing: existing),
                       ["2/front", "1/front"])
        // 旧表面已经不存在（断屏/重建之后）：不能往一张没有的表面上画
        XCTAssertEqual(LayerManager.handoverKeys(current: "1/front", previous: "9/front", existing: existing),
                       ["1/front"])
    }

    // MARK: - 产品路径：连续三帧走一遍 `.behind` → `.front`

    private func balloon(id: BalloonID = 1, layer: BalloonLayer, x: Float) -> BalloonSnapshot {
        BalloonSnapshot(
            id: id, shape: .round, color: .ice, layer: layer,
            vertices: [SIMD2<Float>(x, 0), SIMD2<Float>(x + 0.01, 0),
                       SIMD2<Float>(x + 0.01, 0.01), SIMD2<Float>(x, 0.01)],
            loopSizes: [4], lambdaPerVertex: [1, 1, 1, 1], regionShape: [0],
            nozzle: NozzleSnapshot(base: .zero, axis: SIMD2(0, -1), isTied: true, lipWidth: 0.01),
            contactNormals: [], isSelected: false, isGrabbed: false, isPinned: false,
            isAutoInflating: false, pressureDeltaPa: 0, totalMoles: 1, fillRatio: 1,
            dominantSpecies: .air, centroid: SIMD2(x + 0.005, 0.005))
    }

    private func snapshot(tick: Int, balloons: [BalloonSnapshot]) -> WorldSnapshot {
        WorldSnapshot(tick: tick, simTime: Double(tick) * 0.001, balloons: balloons, connections: [],
                      sharedNozzleNodes: [], isPaused: false, effectiveTimeScale: 1, stepDuration: 0.001)
    }

    private func makeManagers() throws -> (LayerManager, DisplayManager) {
        try XCTSkipIf(MTLCreateSystemDefaultDevice() == nil, "没有可用的Metal设备")
        try XCTSkipIf(NSScreen.screens.isEmpty, "没有可用的屏幕")
        let layers = LayerManager()
        let displays = DisplayManager()
        displays.mainOnly = true
        displays.refresh()
        layers.rebuild(displays: displays)
        // 必须先注册形状资产：`LayerManager.render`的第一道过滤是
        // `where registered.contains(b.shape.rawValue)`（`renderer.registeredShapes`），
        // 没注册过的形状连分派都不会发生，`lastFrameAssignment`会是空的——
        // 本文件的每一条断言都问「这只球被画在哪几张表面上」，不注册就全都恒空。
        // （2026-09-18 收尾轮踩到：这几条原本编译得过但一跑全红，就是漏了这一步。）
        layers.register(asset: try roundAsset())
        return (layers, displays)
    }

    /// 读工作树里的 round 网格。只用来让形状「被注册过」，本文件不比对任何像素，
    /// 所以资产轨是否正在重算这份文件都不影响结论；真的读不到就跳过，不把别的轨的中间态算成失败。
    private func roundAsset() throws -> BalloonMeshAsset {
        let url = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
            .appendingPathComponent("Resources/meshes/round.balloonmesh")
        guard let data = try? Data(contentsOf: url), let asset = try? BalloonMeshAsset.load(data) else {
            throw XCTSkip("读不到 Resources/meshes/round.balloonmesh（工作目录 \(FileManager.default.currentDirectoryPath)）")
        }
        return asset
    }

    /// 哪几张表面上画了这只球。
    private func surfacesDrawing(_ id: BalloonID, _ layers: LayerManager) -> Set<String> {
        Set(layers.lastFrameAssignment.filter { $0.value.contains(id) }.map { $0.key })
    }

    /// 复现＋修复：按下那一帧（`.behind` → `.front`）必须**两张表面都画**，
    /// 下一帧才从旧表面上撤掉。改之前这一帧只有前方层那张画了球、后方层那张被画成空，
    /// 两张表面的呈现不同步就会露出「都没有」的一瞬间。
    func testLayerPromotionDrawsOnBothSurfacesForOneFrameThenReleasesTheOldOne() throws {
        let (layers, displays) = try makeManagers()
        defer { layers.teardown() }
        let id: BalloonID = 1
        guard let displayID = displays.displays.first?.id else { throw XCTSkip("没挑出显示器") }

        // 第一帧：球在退避层（需求方机器上的常态，见调查笔记第九节）
        layers.render(snapshot(tick: 1, balloons: [balloon(id: id, layer: .behind, x: 0)]), displays: displays)
        XCTAssertEqual(surfacesDrawing(id, layers), ["\(displayID)/behind"],
                       "稳态下只该画在它自己那张表面上")

        // 第二帧：按下，`grabBegin`把它提到前方层 —— 这就是会闪的那一帧
        layers.render(snapshot(tick: 2, balloons: [balloon(id: id, layer: .front, x: 0)]), displays: displays)
        XCTAssertEqual(surfacesDrawing(id, layers), ["\(displayID)/front", "\(displayID)/behind"],
                       "换表面那一帧必须新旧两张都画，否则两张表面的呈现不同步就会漏出空白帧")

        // 第三帧：内容与第二帧逐位相同（按下之后光标不动，快照不再变）。
        // 必须真的提交、并且把旧表面上那份撤掉——不撤就变成「按一下多出一只重影」。
        let before = layers.committedFrameCount
        layers.render(snapshot(tick: 2, balloons: [balloon(id: id, layer: .front, x: 0)]), displays: displays)
        XCTAssertEqual(layers.committedFrameCount, before + 1,
                       "交接的下一帧不能被「相同帧跳过」拦住，否则旧表面上的副本清不掉")
        XCTAssertEqual(surfacesDrawing(id, layers), ["\(displayID)/front"],
                       "交接只持续一帧")

        // 第四帧：还是同一份内容，这时才该恢复「相同帧跳过」（别把省电的那条路径废掉）
        let skipped = layers.skippedIdenticalFrameCount
        layers.render(snapshot(tick: 2, balloons: [balloon(id: id, layer: .front, x: 0)]), displays: displays)
        XCTAssertEqual(layers.skippedIdenticalFrameCount, skipped + 1,
                       "交接结束后「相同帧跳过」要照常生效")
    }

    /// 松手那一帧（`restoreGrabPromotedLayer`：`.front` → `.behind`）走的是同一条路，同样不能闪。
    func testLayerRestoreOnReleaseAlsoHandsOver() throws {
        let (layers, displays) = try makeManagers()
        defer { layers.teardown() }
        let id: BalloonID = 1
        guard let displayID = displays.displays.first?.id else { throw XCTSkip("没挑出显示器") }

        layers.render(snapshot(tick: 1, balloons: [balloon(id: id, layer: .front, x: 0)]), displays: displays)
        XCTAssertEqual(surfacesDrawing(id, layers), ["\(displayID)/front"])

        layers.render(snapshot(tick: 2, balloons: [balloon(id: id, layer: .behind, x: 0)]), displays: displays)
        XCTAssertEqual(surfacesDrawing(id, layers), ["\(displayID)/behind", "\(displayID)/front"],
                       "松手换回退避层的那一帧同样要两张都画")

        layers.render(snapshot(tick: 3, balloons: [balloon(id: id, layer: .behind, x: 0.001)]), displays: displays)
        XCTAssertEqual(surfacesDrawing(id, layers), ["\(displayID)/behind"])
    }

    /// 任何一帧都不能出现「两张表面都没有这只球」——这是闪烁的充分条件，
    /// 把`.behind`/`.normal`/`.front`之间的六种转换全走一遍钉住。
    func testBalloonIsNeverAbsentFromEverySurfaceDuringAnyLayerChange() throws {
        let (layers, displays) = try makeManagers()
        defer { layers.teardown() }
        let id: BalloonID = 1
        var tick = 0
        for from in BalloonLayer.allCases {
            for to in BalloonLayer.allCases where to != from {
                layers.rebuild(displays: displays)   // 每对转换从干净状态起步
                tick += 1
                layers.render(snapshot(tick: tick, balloons: [balloon(id: id, layer: from, x: 0)]), displays: displays)
                XCTAssertFalse(surfacesDrawing(id, layers).isEmpty, "\(from.rawValue) 稳态帧就没画出来")
                tick += 1
                layers.render(snapshot(tick: tick, balloons: [balloon(id: id, layer: to, x: 0)]), displays: displays)
                let drawing = surfacesDrawing(id, layers)
                XCTAssertEqual(drawing.count, 2,
                               "\(from.rawValue) → \(to.rawValue)：换表面那一帧新旧两张都要画，实际画在 \(drawing)")
                tick += 1
                layers.render(snapshot(tick: tick, balloons: [balloon(id: id, layer: to, x: 0)]), displays: displays)
                XCTAssertEqual(surfacesDrawing(id, layers).count, 1,
                               "\(from.rawValue) → \(to.rawValue)：交接该结束了")
            }
        }
    }

    /// 不换层时不能多画：稳态下每只球只出现在一张表面上（交接规则不能把常态也变成画两份）。
    func testSteadyStateDrawsEachBalloonExactlyOnce() throws {
        let (layers, displays) = try makeManagers()
        defer { layers.teardown() }
        let ids: [BalloonID] = [1, 2, 3]
        for tick in 1...4 {
            let balloons = ids.enumerated().map {
                balloon(id: $0.element, layer: BalloonLayer.allCases[$0.offset % BalloonLayer.allCases.count],
                        x: Float($0.offset) * 0.02 + Float(tick) * 0.0001)
            }
            layers.render(snapshot(tick: tick, balloons: balloons), displays: displays)
            for id in ids {
                XCTAssertEqual(surfacesDrawing(id, layers).count, 1,
                               "第\(tick)帧：气球\(id)被画在了 \(surfacesDrawing(id, layers))")
            }
        }
    }
}
