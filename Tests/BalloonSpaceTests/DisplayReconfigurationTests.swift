import XCTest
import AppKit
import BalloonCore
@testable import BalloonSpace

/// 分辨率变更（接入／断开镜像的外接显示器）之后「整个渲染不可见」与「设置窗口挡住其他应用的点击」
/// （需求方 2026-09-18 第21条，轨八）。全部离屏，不读真实 `NSScreen`、不开窗口。
///
/// 场景取自需求方本机 1.1.0 实测那一次的日志（`data/investigations/display-reconfiguration/`）：
/// 外接 4K（displayID=3，3840×2160 pt @1x，物理宽 1204.1 mm）断开，回到内置屏
/// （displayID=1，1710×1112 pt @2x，物理宽 290.5 mm）。
final class DisplayReconfigurationTests: XCTestCase {

    // 实测那一次的两块屏
    private let externalPoints = 3840.0, externalMM = 1204.1
    private let builtinPoints = 1710.0, builtinMM = 290.5
    /// 「默认气球大小」按内置屏回填出来的出厂值（9.18%）——需求方配置里就是这一份。
    private var percent: Double {
        SettingsStore.defaultBalloonSizePercent(screenWidthPoints: builtinPoints,
                                                screenWidthMillimeters: builtinMM)
    }

    private func probe(id: Int, points: Double, heightPoints: Double, mm: Double, scale: Double,
                       originX: Double = 0, originY: Double = 0) -> ScreenProbe {
        ScreenProbe(displayID: id,
                    frame: NSRect(x: originX, y: originY, width: points, height: heightPoints),
                    backingScaleFactor: scale, physicalWidthMillimeters: mm)
    }

    // MARK: - (甲) 真因一：重配后没有重算 displayScale

    /// **这一条就是需求方日志里那条致命项 `displayScaleDrift` 的离屏复现。**
    ///
    /// 应用是在外接 4K 当主屏时启动的，`applyDisplayScale()` 于是按 1204.1 mm 算出 0.3627。
    /// 拔掉之后 `screensChanged()` 只 `refresh()` 不重算比例，`displayScale` 停在 0.3627，
    /// 而 `pointsPerMeter = 屏宽点/物理宽 × displayScale × 1000` 里的前两项已经换成了内置屏，
    /// 结果整体差一个「两块屏物理宽度之比」= 4.14 倍。
    func testDisplayScaleMustBeRecomputedWhenMainScreenPhysicalWidthChanges() {
        let external = probe(id: 3, points: externalPoints, heightPoints: 2160, mm: externalMM, scale: 1)
        let builtin = probe(id: 1, points: builtinPoints, heightPoints: 1112, mm: builtinMM, scale: 2)

        // 外接屏当主屏时算出来的比例（启动路径）
        let scaleOnExternal = AppDelegate.displayScale(percent: percent, screenWidthPoints: externalPoints,
                                                       screenWidthMillimeters: externalMM)!
        XCTAssertEqual(scaleOnExternal, 0.362683, accuracy: 1e-5, "与实测日志里的 0.362660 对得上")
        let ppmOnExternal = DisplayManager.pointsPerMeter(main: external, displayScale: scaleOnExternal).value
        XCTAssertEqual(ppmOnExternal, 1156.51, accuracy: 0.2, "与实测日志里的 1156.5133 对得上")

        // 改前：拔掉外接屏之后比例不重算
        let ppmStale = DisplayManager.pointsPerMeter(main: builtin, displayScale: scaleOnExternal).value
        XCTAssertEqual(ppmStale, 2134.55, accuracy: 0.5, "与实测日志里的 2134.5524 对得上")

        // 改后：`applyScreenReconfiguration` 先 `applyDisplayScale()` 再 `refresh()`
        let scaleOnBuiltin = AppDelegate.displayScale(percent: percent, screenWidthPoints: builtinPoints,
                                                      screenWidthMillimeters: builtinMM)!
        let ppmFixed = DisplayManager.pointsPerMeter(main: builtin, displayScale: scaleOnBuiltin).value
        XCTAssertEqual(ppmFixed, 515.01, accuracy: 0.5, "与实测日志里（重启之后那一份）的 515.0099 对得上")

        // 误差正好是两块屏物理宽度之比
        XCTAssertEqual(ppmStale / ppmFixed, externalMM / builtinMM, accuracy: 1e-6)
        XCTAssertEqual(ppmStale / ppmFixed, 4.1449, accuracy: 1e-3)
    }

    /// 反方向（接上镜像的外接屏）：比例不重算时气球缩到 1/4，而且全部挤在左下角——
    /// 这正是需求方看到的「整个渲染不可见」。一只 12 英寸（0.3048 m）的气球在 3840 宽的屏上
    /// 只剩 85 点，占屏宽 2.2%。
    func testConnectingExternalWithoutRecomputeShrinksBalloonsToACorner() {
        let external = probe(id: 3, points: externalPoints, heightPoints: 2160, mm: externalMM, scale: 1)
        let scaleOnBuiltin = AppDelegate.displayScale(percent: percent, screenWidthPoints: builtinPoints,
                                                      screenWidthMillimeters: builtinMM)!
        let stale = DisplayManager.pointsPerMeter(main: external, displayScale: scaleOnBuiltin).value
        let balloonMeters = 12 * 0.0254
        XCTAssertEqual(balloonMeters * stale, 85.0, accuracy: 1.0)
        XCTAssertLessThan(balloonMeters * stale / externalPoints, 0.023, "占屏宽不到 2.3%，肉眼就是「没了」")

        // 区域也跟着夸大 4.14 倍：原来撑满 3.32 m 的气球现在只占 13.76 m 区域的左下角
        let staleRegion = DisplayManager.regions(screens: [external], pointsPerMeter: stale)[0].frame
        XCTAssertEqual(staleRegion.width, 13.76, accuracy: 0.05)

        // 改后：重算比例，同一只球占屏宽仍然是设置里的 9.18%
        let fixed = DisplayManager.pointsPerMeter(
            main: external,
            displayScale: AppDelegate.displayScale(percent: percent, screenWidthPoints: externalPoints,
                                                   screenWidthMillimeters: externalMM)!).value
        XCTAssertEqual(balloonMeters * fixed / externalPoints * 100, percent, accuracy: 0.05)
        let fixedRegion = DisplayManager.regions(screens: [external], pointsPerMeter: fixed)[0].frame
        XCTAssertEqual(fixedRegion.width, 3.32, accuracy: 0.02, "区域的米数只该跟着物理尺寸走，不跟分辨率走")
    }

    /// **比例修好之后，允许区域的「宽度」（米）与屏幕无关**——这条是「位置重映射大多数时候
    /// 不必做」那个闸的依据，也是需求方两份日志里外接 4K 与内置屏的区域宽都是 3.3203 的原因。
    ///
    /// 道理：`displayScale` 正比于主屏物理宽度（「默认气球大小」是屏宽的百分比、基准是
    /// 12 英寸球占 1/8），而 `pointsPerMeter = 点/毫米 × displayScale × 1000` 里的物理宽度
    /// 正好约掉，于是区域宽恒定。随屏幕变的只有**高度**（宽高比不同）。
    func testRegionWidthInMetersIsIndependentOfTheScreenOnceScaleIsRecomputed() {
        func regionOf(points: Double, heightPoints: Double, mm: Double) -> BoardRect {
            let scale = AppDelegate.displayScale(percent: percent, screenWidthPoints: points,
                                                 screenWidthMillimeters: mm)!
            let p = probe(id: 1, points: points, heightPoints: heightPoints, mm: mm, scale: 1)
            let ppm = DisplayManager.pointsPerMeter(main: p, displayScale: scale).value
            return DisplayManager.regions(screens: [p], pointsPerMeter: ppm)[0].frame
        }
        let external = regionOf(points: externalPoints, heightPoints: 2160, mm: externalMM)
        let builtin = regionOf(points: builtinPoints, heightPoints: 1112, mm: builtinMM)
        XCTAssertEqual(external.width, 3.3203, accuracy: 0.002, "与实测日志一致")
        XCTAssertEqual(builtin.width, 3.3203, accuracy: 0.002, "与实测日志一致")
        XCTAssertEqual(external.width, builtin.width, accuracy: 1e-9, "区域宽度必须与屏幕无关")
        // 高度确实跟着宽高比变（1.8677 对 2.1592，与两份日志一致）
        XCTAssertEqual(external.height, 1.8677, accuracy: 0.002)
        XCTAssertEqual(builtin.height, 2.1592, accuracy: 0.002)
        XCTAssertNotEqual(external.height, builtin.height)
    }

    /// 诊断能不能抓到这一条：既有的 `displayScaleDrift` 判据在重配后必须报致命项，
    /// 重算之后必须干净。需求方那份日志里它确实报了，只是没人在重配路径上修。
    func testDiagnosticsFlagsScaleDriftAfterReconfiguration() {
        let builtin = probe(id: 1, points: builtinPoints, heightPoints: 1112, mm: builtinMM, scale: 2)
        let staleScale = AppDelegate.displayScale(percent: percent, screenWidthPoints: externalPoints,
                                                  screenWidthMillimeters: externalMM)!
        let freshScale = AppDelegate.displayScale(percent: percent, screenWidthPoints: builtinPoints,
                                                  screenWidthMillimeters: builtinMM)!

        func snapshot(displayScale: Double) -> DisplayStateSnapshot {
            var s = DisplayStateSnapshot()
            let ppm = DisplayManager.pointsPerMeter(main: builtin, displayScale: displayScale).value
            s.screens = [builtin]
            s.selectedDisplayIDs = [1]
            s.regions = DisplayManager.regions(screens: [builtin], pointsPerMeter: ppm)
            s.surfaces = BalloonLayer.allCases.map {
                SurfaceProbe(displayID: 1, layer: $0, screenFrame: builtin.frame, contentsScale: 2)
            }
            s.pointsPerMeter = ppm
            s.displayScale = displayScale
            s.defaultBalloonSizePercent = percent
            s.expectedDisplayScale = freshScale
            s.mainDisplayOnly = false
            return s
        }
        XCTAssertTrue(DisplayDiagnostics.analyze(snapshot(displayScale: staleScale))
                        .contains { $0.code == "displayScaleDrift" && $0.severity == .fatal })
        XCTAssertFalse(DisplayDiagnostics.analyze(snapshot(displayScale: freshScale))
                        .contains { $0.code == "displayScaleDrift" })
    }

    // MARK: - (甲)(乙) 真因二：帧循环停摆

    /// 帧循环停摆的判据：`>= .frozen` 时 `CADisplayLink` 本来就是暂停的，不能报停摆；
    /// 低于 `frozen` 的档位下超过门限没有一帧就是停摆。
    func testFrameLoopStalledOnlyBelowFrozen() {
        for level in [PowerLevel.full, .reduced, .idle] {
            XCTAssertTrue(AppDelegate.frameLoopStalled(level: level, secondsSinceLastTick: 5))
            XCTAssertFalse(AppDelegate.frameLoopStalled(level: level, secondsSinceLastTick: 1))
        }
        for level in [PowerLevel.frozen, .frozenHidden, .released] {
            XCTAssertFalse(AppDelegate.frameLoopStalled(level: level, secondsSinceLastTick: 3600),
                           "\(level.description)档下不回调是正常的，不能误报")
        }
        // 门限至少要是 idle 档最低速率（1 Hz，`idleFrameRateRange.minimum`）的两倍以上
        XCTAssertGreaterThanOrEqual(AppDelegate.frameLoopStallSeconds, 2.0)
    }

    /// **诊断补洞**：需求方那次故障里，这份快照的每一项都是绿的（表面齐全、设备齐全、区域正确），
    /// 真因（帧循环停了）一个字段都看不出来，只能靠「持续成立的致命项却再没有一份自检快照落盘」
    /// 间接推断。补上帧循环四项之后，同样一份几何必须直接报出 `frameLoopStalled`。
    func testDiagnosticsReportsFrameLoopStallOnOtherwiseHealthyGeometry() {
        let builtin = probe(id: 1, points: builtinPoints, heightPoints: 1112, mm: builtinMM, scale: 2)
        var s = DisplayStateSnapshot()
        s.screens = [builtin]
        s.selectedDisplayIDs = [1]
        s.pointsPerMeter = 515.01
        s.displayScale = 0.0875
        s.regions = DisplayManager.regions(screens: [builtin], pointsPerMeter: s.pointsPerMeter)
        s.surfaces = BalloonLayer.allCases.map {
            SurfaceProbe(displayID: 1, layer: $0, screenFrame: builtin.frame, contentsScale: 2)
        }
        s.mainDisplayOnly = false
        // 没有测量帧循环时（离屏构造的快照）这一组判据整个不参与——既有套件的
        // 「健康配置不该有任何异常」不受影响
        XCTAssertTrue(DisplayDiagnostics.analyze(s).isEmpty, "\(DisplayDiagnostics.analyze(s).map { $0.code })")

        s.secondsSinceLastFrameTick = 42
        s.powerLevel = .full
        let codes = DisplayDiagnostics.analyze(s).map { $0.code }
        XCTAssertTrue(codes.contains("frameLoopStalled"), "\(codes)")
        XCTAssertTrue(DisplayDiagnostics.report(s).contains("距上一帧"), "报告里要看得见这一项")

        // 档位本来就冻结时不报
        s.powerLevel = .frozen
        XCTAssertFalse(DisplayDiagnostics.analyze(s).map { $0.code }.contains("frameLoopStalled"))
        // link 干脆没建出来（`NSScreen.main` 为 nil）也要报
        s.powerLevel = .full
        s.secondsSinceLastFrameTick = 0.1
        s.hasDisplayLink = false
        XCTAssertTrue(DisplayDiagnostics.analyze(s).map { $0.code }.contains("noDisplayLink"))
    }

    // MARK: - 多条通知的合并（去抖）

    /// 一次插拔里 macOS 连发的那一串通知只执行最后一条。
    func testCoalescerKeepsOnlyTheLastOfABurst() {
        // 紧挨着的一串（50 ms 一条）只落一次，落在最后一条之后一个窗口期
        let burst = [0.0, 0.05, 0.10, 0.15]
        XCTAssertEqual(ScreenChangeCoalescer.executionTimes(notifications: burst, quietWindow: 0.4),
                       [0.15 + 0.4])
        // 空串不执行
        XCTAssertTrue(ScreenChangeCoalescer.executionTimes(notifications: [], quietWindow: 0.4).isEmpty)
        // 需求方实测那四条相隔 3 到 9 秒，是四次真正的几何变化，各执行一次
        let field = [0.0, 8.3, 8.8, 11.9]
        XCTAssertEqual(ScreenChangeCoalescer.executionTimes(notifications: field, quietWindow: 0.4).count, 4)
        // 窗口取值落在需求给的 200 到 500 ms 里
        XCTAssertGreaterThanOrEqual(ScreenChangeCoalescer.quietWindow, 0.2)
        XCTAssertLessThanOrEqual(ScreenChangeCoalescer.quietWindow, 0.5)
    }

    // MARK: - 位置映射

    private func region(_ id: Int, _ x: Double, _ y: Double, _ w: Double, _ h: Double) -> DisplayRegion {
        DisplayRegion(id: id, frame: BoardRect(x: x, y: y, width: w, height: h))
    }

    /// 映射规则：按在旧主屏区域里的相对位置落到新主屏区域的同一相对位置。
    func testRemapKeepsRelativePosition() {
        let old = BoardRect(x: 0, y: 0, width: 3.32, height: 1.87)
        let new = BoardRect(x: 0, y: 0, width: 3.32, height: 2.16)
        // 四角到四角、正中到正中
        XCTAssertEqual(DisplayManager.remap(point: Vector2(x: 0, y: 0), from: old, to: new).y, 0, accuracy: 1e-9)
        let topRight = DisplayManager.remap(point: Vector2(x: old.maxX, y: old.maxY), from: old, to: new)
        XCTAssertEqual(topRight.x, new.maxX, accuracy: 1e-9)
        XCTAssertEqual(topRight.y, new.maxY, accuracy: 1e-9)
        let middle = DisplayManager.remap(point: Vector2(x: old.width / 2, y: old.height / 2), from: old, to: new)
        XCTAssertEqual(middle.x, new.width / 2, accuracy: 1e-9)
        XCTAssertEqual(middle.y, new.height / 2, accuracy: 1e-9)
        // 3/4 高处仍然在 3/4 高处
        let q = DisplayManager.remap(point: Vector2(x: 0.25 * old.width, y: 0.75 * old.height), from: old, to: new)
        XCTAssertEqual(q.y / new.height, 0.75, accuracy: 1e-9)
    }

    /// 越界的夹回可见区，并留出气球半宽的边距；旧区域退化时取正中、不产生 NaN。
    func testRemapClampsAndSurvivesDegenerateInput() {
        let old = BoardRect(x: 0, y: 0, width: 3.32, height: 1.87)
        let new = BoardRect(x: 0, y: 0, width: 0.80, height: 0.52)
        let margin = 0.15
        // 原来就在区域外（需求方日志里那三只 `balloonOutsideAllRegions`）
        let outside = DisplayManager.remap(point: Vector2(x: 5.0, y: -0.3), from: old, to: new, margin: margin)
        XCTAssertGreaterThanOrEqual(outside.x, new.minX + margin - 1e-9)
        XCTAssertLessThanOrEqual(outside.x, new.maxX - margin + 1e-9)
        XCTAssertGreaterThanOrEqual(outside.y, new.minY + margin - 1e-9)
        XCTAssertLessThanOrEqual(outside.y, new.maxY - margin + 1e-9)
        // 区域比两倍边距还窄时退回不留边距，而不是算出负宽度
        let tiny = BoardRect(x: 0, y: 0, width: 0.1, height: 0.1)
        let inTiny = DisplayManager.remap(point: Vector2(x: 3, y: 3), from: old, to: tiny, margin: margin)
        XCTAssertTrue(inTiny.x.isFinite && inTiny.y.isFinite)
        XCTAssertLessThanOrEqual(inTiny.x, tiny.maxX + 1e-9)
        // 旧区域退化（上一次是零屏）：该轴取正中
        let degenerate = BoardRect(x: 0, y: 0, width: 0, height: 0)
        let mid = DisplayManager.remap(point: Vector2(x: 9, y: 9), from: degenerate, to: new)
        XCTAssertEqual(mid.x, new.width / 2, accuracy: 1e-9)
        XCTAssertEqual(mid.y, new.height / 2, accuracy: 1e-9)
    }

    /// 一整串布局变化（双屏 → 镜像单屏 → 单屏，1x↔2x，主屏换位）逐步映射之后，
    /// 气球每一步都留在当前主屏区域里。
    func testRemapAcrossLayoutSequenceKeepsBalloonsInsideEveryStep() {
        let sequence: [[DisplayRegion]] = [
            // 双屏：主屏在 (0,0)，副屏在右
            [region(1, 0, 0, 3.32, 2.16), region(2, 3.32, 0, 5.2, 2.9)],
            // 镜像单屏（外接 4K 当主屏，物理宽大得多）
            [region(3, 0, 0, 3.32, 1.87)],
            // 回到单屏内置（2x）
            [region(1, 0, 0, 3.32, 2.16)],
            // 主屏换位：主屏仍在原点，副屏在左（负坐标）
            [region(1, 0, 0, 3.32, 2.16), region(2, -5.2, 0, 5.2, 2.9)]
        ]
        var points = [Vector2(x: 0.05, y: 0.05), Vector2(x: 3.30, y: 2.10), Vector2(x: 1.6, y: 1.0)]
        for i in 1..<sequence.count {
            let old = DisplayManager.mainRegion(of: sequence[i - 1])!
            let new = DisplayManager.mainRegion(of: sequence[i])!
            points = points.map { DisplayManager.remap(point: $0, from: old, to: new, margin: 0.15) }
            for p in points {
                XCTAssertTrue(new.contains(p), "第\(i)步之后 \(p) 不在主屏区域 \(new) 里")
            }
        }
    }

    /// 主屏就是 frame 原点在 (0,0) 的那一块，即使它不是数组第一项（主屏换位、副屏负坐标）。
    func testMainRegionPicksTheScreenAtOrigin() {
        let regions = [region(2, -5.2, 0, 5.2, 2.9), region(1, 0, 0, 3.32, 2.16)]
        XCTAssertEqual(DisplayManager.mainRegion(of: regions)?.width, 3.32)
        XCTAssertNil(DisplayManager.mainRegion(of: []))
    }

    /// 几何没变的那几条通知不重映射（需求方那次四条里有三条几何完全一样，
    /// 每条都映射一次会把球越推越偏）。
    func testRegionsEquivalentSkipsRedundantRemap() {
        let a = BoardRect(x: 0, y: 0, width: 3.32, height: 1.87)
        XCTAssertTrue(DisplayManager.regionsEquivalent(a, a))
        XCTAssertTrue(DisplayManager.regionsEquivalent(a, BoardRect(x: 0, y: 0, width: 3.32 + 1e-9,
                                                                   height: 1.87)))
        XCTAssertFalse(DisplayManager.regionsEquivalent(a, BoardRect(x: 0, y: 0, width: 3.32, height: 2.16)))
        XCTAssertFalse(DisplayManager.regionsEquivalent(a, nil))
        XCTAssertTrue(DisplayManager.regionsEquivalent(nil, nil))
    }

    /// 映射只动位置，其余九个字段一字不改——「保持气球的状态」就落在这一条上。
    func testRemappedWorldKeepsEveryOtherField() {
        let saved = WorldPersistence.SavedWorld(
            savedAt: Date(),
            balloons: [WorldPersistence.SavedBalloon(shape: "bunny", color: .rose, x: 3.0, y: 1.8,
                                                     fill: 0.83, species: .helium, tied: false,
                                                     autoInflating: true, layer: "behind",
                                                     decor: nil, layerIsExplicit: true,
                                                     retreatDisabled: true)],
            connections: [])
        let old = BoardRect(x: 0, y: 0, width: 3.32, height: 1.87)
        let new = BoardRect(x: 0, y: 0, width: 0.80, height: 0.52)
        let moved = WorldPersistence.remapped(saved, from: old, to: new, margin: 0)
        let b = moved.balloons[0]
        XCTAssertEqual(b.shape, "bunny")
        XCTAssertEqual(b.color.key, BalloonColor.rose.key)
        XCTAssertEqual(b.fill, 0.83)
        XCTAssertEqual(b.species, .helium)
        XCTAssertEqual(b.tied, false)
        XCTAssertEqual(b.autoInflating, true)
        XCTAssertEqual(b.layer, "behind")
        XCTAssertEqual(b.layerIsExplicit, true)
        XCTAssertEqual(b.retreatDisabled, true)
        // 位置按相对位置落到新区域
        XCTAssertEqual(b.x / new.width, 3.0 / old.width, accuracy: 1e-9)
        XCTAssertEqual(b.y / new.height, 1.8 / old.height, accuracy: 1e-9)
        XCTAssertNotEqual(b.x, 3.0)
    }

    // MARK: - 兜底触发条件

    func testNeedsFallbackRestartCases() {
        // 健康：1 块屏、1 个区域、3 张表面、设备齐全
        XCTAssertFalse(DisplayManager.needsFallbackRestart(screenCount: 1, regionCount: 1,
                                                           surfaceCount: 3, allSurfacesHaveDevice: true))
        // 零屏幕（合盖／切换中的一瞬间）不算失败，等下一条通知
        XCTAssertFalse(DisplayManager.needsFallbackRestart(screenCount: 0, regionCount: 0,
                                                           surfaceCount: 0, allSurfacesHaveDevice: true))
        // 有屏幕却没算出区域
        XCTAssertTrue(DisplayManager.needsFallbackRestart(screenCount: 1, regionCount: 0,
                                                          surfaceCount: 0, allSurfacesHaveDevice: true))
        // 有屏幕却没建出表面
        XCTAssertTrue(DisplayManager.needsFallbackRestart(screenCount: 1, regionCount: 1,
                                                          surfaceCount: 0, allSurfacesHaveDevice: true))
        // 表面数对不上「区域数×层数」（少了一块屏的三张）
        XCTAssertTrue(DisplayManager.needsFallbackRestart(screenCount: 2, regionCount: 2,
                                                          surfaceCount: 3, allSurfacesHaveDevice: true))
        // 有层没绑 Metal 设备（`nextDrawable()` 恒为 nil，决策98）
        XCTAssertTrue(DisplayManager.needsFallbackRestart(screenCount: 1, regionCount: 1,
                                                          surfaceCount: 3, allSurfacesHaveDevice: false))
    }

    // MARK: - 1x↔2x：表面必须跟着重建

    /// 分辨率／缩放变更后表面若不重建，`contentsScale` 与 `drawableSize` 会停在旧值上，
    /// 既有的 `drawableSizeMismatch` 判据能抓到——这也是重配路径必须 `rebuild` 的理由。
    func testStaleContentsScaleAfterScaleChangeIsCaught() {
        let builtin = probe(id: 1, points: builtinPoints, heightPoints: 1112, mm: builtinMM, scale: 2)
        var s = DisplayStateSnapshot()
        s.screens = [builtin]
        s.selectedDisplayIDs = [1]
        s.pointsPerMeter = 515.01
        s.displayScale = 0.0875
        s.regions = DisplayManager.regions(screens: [builtin], pointsPerMeter: s.pointsPerMeter)
        s.mainDisplayOnly = false
        // 旧表面：按外接屏的 1x 建的 drawableSize，屏幕却已经是 2x 的内置屏
        s.surfaces = BalloonLayer.allCases.map {
            SurfaceProbe(displayID: 1, layer: $0, screenFrame: builtin.frame,
                         drawableSize: CGSize(width: builtinPoints, height: 1112), contentsScale: 2)
        }
        XCTAssertTrue(DisplayDiagnostics.analyze(s).map { $0.code }.contains("drawableSizeMismatch"))
        // 重建之后（2x）干净
        s.surfaces = BalloonLayer.allCases.map {
            SurfaceProbe(displayID: 1, layer: $0, screenFrame: builtin.frame, contentsScale: 2)
        }
        XCTAssertFalse(DisplayDiagnostics.analyze(s).map { $0.code }.contains("drawableSizeMismatch"))
    }
}
